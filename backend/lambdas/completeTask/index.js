'use strict';

const { GetCommand, QueryCommand, TransactWriteCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { randomUUID } = require('node:crypto');
const {
  getUserSub,
  isValidCategory,
  todayString,
  computeCompletionUpdate,
  evaluateAchievements,
  requiresDedicatedCheckIn,
  http,
  dynamo,
} = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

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
  // Personal Goal XP must be earned by checking into an actual goal
  // (POST /me/goals/{goalId}/checkin) - rejecting it here closes off the
  // old generic path as a way to earn that XP with zero recorded progress.
  // This is a deliberate behavior change for any not-yet-updated client
  // still calling this route for Personal Goals: it now gets a clear 400
  // instead of silently awarding XP.
  if (requiresDedicatedCheckIn(categoryId)) {
    return http.badRequest('This category requires checking into a specific goal - update the app to continue.');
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

  // Step 2: compute the new streak/XP/rank. Shared with the personal-goal
  // check-in path (lifemaxxing-shared/completionMath.js) so the two can
  // never calculate this differently.
  const {
    newStreak,
    xp,
    categoryXPAlreadyToday,
    totalXPAlreadyToday,
    isFirstActivityToday,
    newActiveDaysAllTime,
    newTotalXP,
    newRank,
  } = computeCompletionUpdate({
    categoryId,
    categoryStats,
    user,
    serverDate,
    durationSeconds: durationSeconds ?? undefined,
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
              // Lets the Friends Activity Feed say "25m Focus session"
              // instead of just "Focus session" - harmless to omit for
              // every other category.
              ...(categoryId === 'FOCUS' ? { durationSeconds } : {}),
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
  const newlyUnlocked = await evaluateAchievements({
    ddb,
    TableNames,
    QueryCommand,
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
