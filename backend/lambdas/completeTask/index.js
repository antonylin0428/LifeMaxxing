'use strict';

const { GetCommand, QueryCommand, TransactWriteCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { randomUUID } = require('node:crypto');
const {
  getUserSub,
  isValidCategory,
  calculateAwardedXP,
  computeRank,
  todayString,
  daysBetween,
  http,
  dynamo,
} = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

// Fitness rest days don't break the streak; every other category breaks on
// any missed scheduled day. MVP keeps this as a flat per-category rule.
const REST_DAY_ELIGIBLE_CATEGORIES = new Set(['FITNESS']);

exports.handler = async (event) => {
  let userSub;
  try {
    userSub = getUserSub(event);
  } catch {
    return http.unauthorized('Missing or invalid identity claim');
  }

  let body;
  try {
    body = JSON.parse(event.body || '{}');
  } catch {
    return http.badRequest('Request body must be valid JSON');
  }

  const { categoryId, idempotencyKey, photoS3Key, durationSeconds } = body;
  if (!categoryId || !isValidCategory(categoryId)) {
    return http.badRequest('categoryId is required and must be a known category');
  }
  if (!idempotencyKey || typeof idempotencyKey !== 'string') {
    return http.badRequest('idempotencyKey is required');
  }
  if (photoS3Key !== undefined && photoS3Key !== null) {
    if (typeof photoS3Key !== 'string' || !photoS3Key.startsWith('gym-photos/')) {
      return http.badRequest('photoS3Key must start with gym-photos/');
    }
  }
  if (categoryId === 'FOCUS') {
    if (typeof durationSeconds !== 'number' || durationSeconds <= 0) {
      return http.badRequest('durationSeconds is required for FOCUS and must be a positive number');
    }
  }

  const dailyLogPK = `USER#${userSub}`;

  // Step 1: read current CategoryStats and Users state to compute the new streak/XP.
  const [categoryStatsRes, userRes] = await Promise.all([
    ddb.send(new GetCommand({
      TableName: TableNames.CATEGORY_STATS,
      Key: { PK: `USER#${userSub}`, SK: `CATEGORY#${categoryId}` },
    })),
    ddb.send(new GetCommand({
      TableName: TableNames.USERS,
      Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    })),
  ]);

  const categoryStats = categoryStatsRes.Item || {
    PK: `USER#${userSub}`,
    SK: `CATEGORY#${categoryId}`,
    currentStreak: 0,
    longestStreak: 0,
    lastCompletedDate: null,
    categoryXPToday: 0,
    lastXPDate: null,
    freezesAvailable: 1,
    freezesUsedThisWeek: 0,
  };
  const user = userRes.Item;
  if (!user) {
    // Profile rows are created by the Cognito PostConfirmation trigger
    // (lambdas/postConfirmation) right after sign-up - this should be
    // unreachable in normal operation.
    return http.notFound('User profile not found');
  }

  // Day boundary is the user's own calendar day, not UTC's - this is what
  // "resets at midnight" has to mean once users aren't all in one timezone.
  const serverDate = todayString(user.timezone);
  // FOCUS allows multiple sessions per day; each session gets its own log row
  // keyed by idempotencyKey. Other categories are once-per-day, keyed by date+category.
  const dailyLogSK = categoryId === 'FOCUS'
    ? `LOG#${serverDate}#${categoryId}#${idempotencyKey}`
    : `LOG#${serverDate}#${categoryId}`;

  // Reset the per-category daily cap counter if it's a new day.
  const categoryXPAlreadyToday = categoryStats.lastXPDate === serverDate ? categoryStats.categoryXPToday : 0;
  const totalXPAlreadyToday = user.totalXPTodayDate === serverDate ? user.totalXPToday : 0;

  // Step 2: compute the new streak count.
  let newStreak;
  if (!categoryStats.lastCompletedDate) {
    newStreak = 1;
  } else {
    const gap = daysBetween(categoryStats.lastCompletedDate, serverDate);
    if (gap === 0) {
      // Idempotency PutItem below will reject this as a duplicate anyway.
      newStreak = categoryStats.currentStreak;
    } else if (gap === 1) {
      newStreak = categoryStats.currentStreak + 1;
    } else if (REST_DAY_ELIGIBLE_CATEGORIES.has(categoryId) && gap <= 2) {
      // One planned rest day does not break a Fitness streak.
      newStreak = categoryStats.currentStreak + 1;
    } else {
      newStreak = 1; // streak broken
    }
  }

  const xp = calculateAwardedXP({
    categoryId,
    streakDaysAfterThisCompletion: newStreak,
    categoryXPAlreadyToday,
    totalXPAlreadyToday,
    durationSeconds: durationSeconds ?? undefined,
  });

  // First completion of ANY category today (used both to reset the daily XP
  // cap counter above and to drive the Century Club all-time active-days count).
  const isFirstActivityToday = user.totalXPTodayDate !== serverDate;
  const newActiveDaysAllTime = (user.activeDaysAllTime || 0) + (isFirstActivityToday ? 1 : 0);

  const newTotalXP = user.totalXP + xp.finalXPAwarded;
  const newRank = computeRank({
    totalXP: newTotalXP,
    activeDaysLast30: user.activeDaysLast30 || 0,
    activeDaysLast60: user.activeDaysLast60 || 0,
    categoryStreakDays: [newStreak], // MVP: full cross-category streak snapshot is a post-MVP enrichment
    eliteWeeksCount: user.eliteWeeksCount || 0,
  });

  const nowIso = new Date().toISOString();

  // Step 3: atomic write. The conditional Put on DailyLogs is the
  // idempotency gate - if this user already completed this category today,
  // the whole transaction fails with no XP awarded.
  try {
    await ddb.send(new TransactWriteCommand({
      TransactItems: [
        {
          Put: {
            TableName: TableNames.DAILY_LOGS,
            Item: {
              PK: dailyLogPK,
              SK: dailyLogSK,
              idempotencyKey,
              xpAwarded: xp.finalXPAwarded,
              completedAtServerTime: nowIso,
              ...(photoS3Key ? { photoS3Key } : {}),
            },
            ConditionExpression: 'attribute_not_exists(PK) AND attribute_not_exists(SK)',
          },
        },
        {
          Put: {
            TableName: TableNames.XP_EVENTS,
            Item: {
              PK: `USER#${userSub}`,
              SK: `EVENT#${nowIso}#${randomUUID()}`,
              categoryId,
              baseXP: xp.baseXP,
              multiplierApplied: xp.multiplier,
              xpAfterMultiplier: xp.xpAfterMultiplier,
              categoryCapApplied: xp.categoryCapApplied,
              dailyCapApplied: xp.dailyCapApplied,
              finalXPAwarded: xp.finalXPAwarded,
              eventType: 'TASK_COMPLETE',
              idempotencyKey,
            },
          },
        },
        {
          Put: {
            TableName: TableNames.CATEGORY_STATS,
            Item: {
              ...categoryStats,
              currentStreak: newStreak,
              longestStreak: Math.max(categoryStats.longestStreak, newStreak),
              lastCompletedDate: serverDate,
              multiplierCache: xp.multiplier,
              categoryXPToday: categoryXPAlreadyToday + xp.finalXPAwarded,
              lastXPDate: serverDate,
            },
          },
        },
        {
          Update: {
            TableName: TableNames.USERS,
            Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
            UpdateExpression: 'SET totalXP = :newTotalXP, totalXPToday = :newTotalXPToday, totalXPTodayDate = :serverDate, #rank = :rankLabel, rankIndex = :rankIndex, updatedAt = :nowIso'
              + (isFirstActivityToday ? ' ADD activeDaysAllTime :oneDay' : ''),
            ExpressionAttributeNames: { '#rank': 'rank' },
            ExpressionAttributeValues: {
              ':newTotalXP': newTotalXP,
              ':newTotalXPToday': totalXPAlreadyToday + xp.finalXPAwarded,
              ':serverDate': serverDate,
              ':rankLabel': newRank.key,
              ':rankIndex': newRank.rankIndex,
              ':nowIso': nowIso,
              ...(isFirstActivityToday ? { ':oneDay': 1 } : {}),
            },
          },
        },
      ],
    }));
  } catch (err) {
    if (err.name === 'TransactionCanceledException') {
      return http.conflict('This category was already completed today');
    }
    console.error('completeTask transaction failed', err);
    return http.serverError();
  }

  // Achievement checks (non-blocking — XP was already committed).
  const newlyUnlocked = await computeNewAchievements({
    userSub,
    categoryId,
    newStreak,
    newActiveDaysAllTime,
    existingAchievements: Array.from(user.achievements || []),
  });

  if (newlyUnlocked.length > 0) {
    try {
      await ddb.send(new UpdateCommand({
        TableName: TableNames.USERS,
        Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
        UpdateExpression: 'ADD achievements :ids',
        ExpressionAttributeValues: { ':ids': new Set(newlyUnlocked) },
      }));
    } catch (err) {
      // Achievement grant failed but XP write already committed — log and continue.
      console.error('achievement grant failed', err);
    }
  }

  return http.ok({
    finalXPAwarded: xp.finalXPAwarded,
    newTotalXP,
    newStreak,
    newMultiplier: xp.multiplier,
    newRank: newRank.key,
    rankChanged: newRank.key !== user.rank,
    categoryXPRemainingToday: Math.max(0, 55 - (categoryXPAlreadyToday + xp.finalXPAwarded)),
    totalXPRemainingToday: Math.max(0, 125 - (totalXPAlreadyToday + xp.finalXPAwarded)),
    newAchievements: newlyUnlocked,
  });
};

const TRIPLE_THREAT_STREAK_DAYS = 14; // 2 weeks
const TRIPLE_THREAT_CATEGORY_COUNT = 3;
const CENTURY_CLUB_ACTIVE_DAYS = 100;

async function computeNewAchievements({ userSub, categoryId, newStreak, newActiveDaysAllTime, existingAchievements }) {
  const has = (id) => existingAchievements.includes(id);
  const earned = [];

  // Deliberately NOT gated on "is this literally the first-ever FITNESS
  // completion" (categoryStats.lastCompletedDate being null before this
  // transaction) - that condition can only ever be true once per account,
  // for good. Any account whose first-ever Fitness completion happened
  // before this achievement existed (or before it was granted correctly)
  // would otherwise be permanently locked out of it, since CategoryStats'
  // lastCompletedDate never resets back to null. Granting it to anyone who
  // completes FITNESS and doesn't have it yet self-heals that case on their
  // very next workout, with identical behavior for genuinely new accounts
  // (their real first completion is also the first time `!has(...)` is true).
  if (categoryId === 'FITNESS' && !has('first-workout')) earned.push('first-workout');
  if (newStreak >= 7  && !has('streak-7'))    earned.push('streak-7');
  if (newStreak >= 30 && !has('iron-will'))   earned.push('iron-will');

  // Triple Threat: 3 categories each holding a >=14-day streak at the same time.
  // The CATEGORY_STATS row for `categoryId` was already updated to `newStreak`
  // by the transaction above, so a plain query reflects the current snapshot.
  if (newStreak >= TRIPLE_THREAT_STREAK_DAYS && !has('triple-threat')) {
    const { Items: allCategoryStats = [] } = await ddb.send(new QueryCommand({
      TableName: TableNames.CATEGORY_STATS,
      KeyConditionExpression: 'PK = :pk',
      ExpressionAttributeValues: { ':pk': `USER#${userSub}` },
    }));
    const qualifyingCategories = allCategoryStats.filter(
      (stat) => (stat.currentStreak || 0) >= TRIPLE_THREAT_STREAK_DAYS
    ).length;
    if (qualifyingCategories >= TRIPLE_THREAT_CATEGORY_COUNT) earned.push('triple-threat');
  }

  // Century Club: at least one goal completed on 100 distinct days since joining.
  if (newActiveDaysAllTime >= CENTURY_CLUB_ACTIVE_DAYS && !has('century-club')) earned.push('century-club');

  return earned;
}
