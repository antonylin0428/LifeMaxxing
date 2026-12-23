'use strict';

const { GetCommand, PutCommand, UpdateCommand, TransactWriteCommand, QueryCommand } = require('@aws-sdk/lib-dynamodb');
const { randomUUID } = require('node:crypto');
const {
  getUserSub,
  todayString,
  computeCompletionUpdate,
  evaluateAchievements,
  buildPersonalGoalGateTransactItem,
  http,
  dynamo,
  normalizeOptionalText,
  validateOptionalText,
  MAX_NOTE_LENGTH,
} = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const PERSONAL_GOALS_TABLE = TableNames.PERSONAL_GOALS;
const CATEGORY_ID = 'PERSONAL_GOALS';

// Checking in on ANY one of a user's goals today earns the category's
// existing daily XP exactly once - the real anti-replay gate is the
// XPGATE#<date> row below (see undoPersonalGoalCheckIn for why it's kept
// separate from, and more permanent than, the DailyLogs row).
exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const goalId = event.pathParameters?.goalId;
  if (!goalId) return http.badRequest('goalId path parameter required');

  let body;
  try { body = JSON.parse(event.body || '{}'); } catch { return http.badRequest('Request body must be valid JSON'); }
  const note = normalizeOptionalText(body.note);
  const noteError = validateOptionalText(note, MAX_NOTE_LENGTH, 'note');
  if (noteError) return http.badRequest(noteError);

  const [{ Item: goal }, { Item: user }] = await Promise.all([
    ddb.send(new GetCommand({ TableName: PERSONAL_GOALS_TABLE, Key: { PK: `USER#${userSub}`, SK: `GOAL#${goalId}` } })),
    ddb.send(new GetCommand({ TableName: TableNames.USERS, Key: { PK: `USER#${userSub}`, SK: 'PROFILE' } })),
  ]);
  if (!goal) return http.notFound('Goal not found');
  if (goal.status !== 'active') return http.badRequest('Only active goals can be checked into');
  if (!user) return http.notFound('User profile not found');

  const serverDate = todayString(user.timezone);
  const checkInKey = { PK: `USER#${userSub}`, SK: `CHECKIN#${goalId}#${serverDate}` };
  const { Item: existingCheckIn } = await ddb.send(new GetCommand({ TableName: PERSONAL_GOALS_TABLE, Key: checkInKey }));

  const nowIso = new Date().toISOString();

  if (existingCheckIn) {
    // Already checked in today - idempotent upsert: this call only edits
    // the note, it never re-attempts the XP gate.
    await ddb.send(new UpdateCommand({
      TableName: PERSONAL_GOALS_TABLE,
      Key: checkInKey,
      UpdateExpression: 'SET note = :note, updatedAt = :now',
      ExpressionAttributeValues: { ':note': note, ':now': nowIso },
    }));
    return http.ok({ goalId, date: serverDate, note, checkedIn: true, reward: null });
  }

  try {
    await ddb.send(new PutCommand({
      TableName: PERSONAL_GOALS_TABLE,
      Item: { ...checkInKey, goalId, date: serverDate, note, createdAt: nowIso, updatedAt: nowIso },
      ConditionExpression: 'attribute_not_exists(PK)',
    }));
  } catch (err) {
    if (err.name !== 'ConditionalCheckFailedException') throw err;
    // Lost a race with a near-simultaneous check-in on this same goal - the
    // row exists either way now, so make sure this request's note still
    // wins rather than silently dropping it. Whichever request's XP
    // transaction below actually succeeds is still arbitrated correctly by
    // the DailyLogs/XPGATE conditions, independent of this.
    await ddb.send(new UpdateCommand({
      TableName: PERSONAL_GOALS_TABLE,
      Key: checkInKey,
      UpdateExpression: 'SET note = :note, updatedAt = :now',
      ExpressionAttributeValues: { ':note': note, ':now': nowIso },
    }));
  }

  // Cached on the goal item itself (like CategoryStats.lastCompletedDate)
  // so listPersonalGoals can show "Last progress: 3 days ago" for every
  // goal in one cheap read, without a history/heatmap query per goal.
  // Independent of whether this check-in actually earns XP below.
  await ddb.send(new UpdateCommand({
    TableName: PERSONAL_GOALS_TABLE,
    Key: { PK: `USER#${userSub}`, SK: `GOAL#${goalId}` },
    UpdateExpression: 'SET lastCheckInDate = :serverDate',
    ExpressionAttributeValues: { ':serverDate': serverDate },
  }));

  const { Item: categoryStatsItem } = await ddb.send(new GetCommand({
    TableName: TableNames.CATEGORY_STATS,
    Key: { PK: `USER#${userSub}`, SK: `CATEGORY#${CATEGORY_ID}` },
  }));
  const categoryStats = categoryStatsItem || {
    PK: `USER#${userSub}`,
    SK: `CATEGORY#${CATEGORY_ID}`,
    currentStreak: 0,
    longestStreak: 0,
    lastCompletedDate: null,
    categoryXPToday: 0,
    lastXPDate: null,
    multiplierCache: null,
    freezesAvailable: 1,
    freezesUsedThisWeek: 0,
  };

  const {
    newStreak,
    xp,
    categoryXPAlreadyToday,
    totalXPAlreadyToday,
    isFirstActivityToday,
    newActiveDaysAllTime,
    newTotalXP,
    newRank,
  } = computeCompletionUpdate({ categoryId: CATEGORY_ID, categoryStats, user, serverDate });

  const xpEventSK = `EVENT#${nowIso}#${randomUUID()}`;
  const xpGateKey = { PK: `USER#${userSub}`, SK: `XPGATE#${serverDate}` };

  // The gate row is permanent (never deleted, even on undo) so a
  // check-in/undo/check-in loop can't farm XP - but that means a *reversed*
  // gate still exists, and the original unconditional "create if absent"
  // Put could never succeed again for the rest of that day, permanently
  // blocking any further legitimate award even though the user currently
  // has zero valid check-ins. Reading the row first lets a reversed gate be
  // reopened (via a conditioned Update) instead of only ever created once.
  const { Item: existingGate } = await ddb.send(new GetCommand({ TableName: PERSONAL_GOALS_TABLE, Key: xpGateKey }));

  // Deliberately stores a *delta* (finalXPAwarded, whether this was the
  // day's first activity) rather than an absolute snapshot of Users'
  // totalXP/totalXPToday/activeDaysAllTime/rank - those fields are shared
  // across every category, so another category's legitimate completion can
  // change them between award and undo. An absolute restore would silently
  // erase that other progress; a relative ADD of the exact awarded amount
  // cannot, regardless of what else has happened to the row since. See
  // undoPersonalGoalCheckIn for the reversal side of this.
  // previousCategoryStats is still a full snapshot because PERSONAL_GOALS'
  // own CategoryStats row can only be touched by this same gate (once/day)
  // or streakFreeze/weeklyMaintenance - undo explicitly restores only the
  // fields this transaction itself wrote, never the freeze-related ones,
  // so those two other writers can't be clobbered either.
  const gateTransactItem = buildPersonalGoalGateTransactItem({
    existingGate,
    xpGateKey,
    goalId,
    xpEventSK,
    finalXPAwarded: xp.finalXPAwarded,
    wasFirstActivityOfDay: isFirstActivityToday,
    previousCategoryStats: categoryStats,
    nowIso,
    tableName: PERSONAL_GOALS_TABLE,
  });

  let xpAwarded = false;
  try {
    await ddb.send(new TransactWriteCommand({
      TransactItems: [
        {
          Put: {
            TableName: TableNames.DAILY_LOGS,
            Item: {
              PK: `USER#${userSub}`,
              SK: `LOG#${serverDate}#${CATEGORY_ID}`,
              idempotencyKey: randomUUID(),
              xpAwarded: xp.finalXPAwarded,
              completedAtServerTime: nowIso,
            },
            ConditionExpression: 'attribute_not_exists(PK) AND attribute_not_exists(SK)',
          },
        },
        gateTransactItem,
        {
          Put: {
            TableName: TableNames.XP_EVENTS,
            Item: {
              PK: `USER#${userSub}`,
              SK: xpEventSK,
              categoryId: CATEGORY_ID,
              baseXP: xp.baseXP,
              multiplierApplied: xp.multiplier,
              xpAfterMultiplier: xp.xpAfterMultiplier,
              categoryCapApplied: xp.categoryCapApplied,
              dailyCapApplied: xp.dailyCapApplied,
              finalXPAwarded: xp.finalXPAwarded,
              eventType: 'TASK_COMPLETE',
              idempotencyKey: randomUUID(),
              goalId,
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
            UpdateExpression: 'SET totalXP = :newTotalXP, totalXPToday = :newTotalXPToday, totalXPTodayDate = :serverDate, #rank = :rankLabel, rankIndex = :rankIndex, updatedAt = :now'
              + (isFirstActivityToday ? ' ADD activeDaysAllTime :oneDay' : ''),
            ExpressionAttributeNames: { '#rank': 'rank' },
            ExpressionAttributeValues: {
              ':newTotalXP': newTotalXP,
              ':newTotalXPToday': totalXPAlreadyToday + xp.finalXPAwarded,
              ':serverDate': serverDate,
              ':rankLabel': newRank.key,
              ':rankIndex': newRank.rankIndex,
              ':now': nowIso,
              ...(isFirstActivityToday ? { ':oneDay': 1 } : {}),
            },
          },
        },
      ],
    }));
    xpAwarded = true;
  } catch (err) {
    if (err.name !== 'TransactionCanceledException') {
      console.error('checkInPersonalGoal XP transaction failed', err);
    }
    // TransactionCanceledException = XP already awarded today via another
    // goal (or a stale client's plain /tasks/complete call) - expected, not
    // an error. The check-in itself was already recorded above either way.
  }

  if (!xpAwarded) {
    return http.ok({ goalId, date: serverDate, note, checkedIn: true, reward: null });
  }

  const newlyUnlocked = await evaluateAchievements({
    ddb,
    TableNames,
    QueryCommand,
    userSub,
    categoryId: CATEGORY_ID,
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
      console.error('achievement grant failed', err);
    }
  }

  return http.ok({
    goalId,
    date: serverDate,
    note,
    checkedIn: true,
    reward: {
      finalXPAwarded: xp.finalXPAwarded,
      newTotalXP,
      newStreak,
      newMultiplier: xp.multiplier,
      newRank: newRank.key,
      rankChanged: newRank.key !== user.rank,
      categoryXPRemainingToday: Math.max(0, 55 - (categoryXPAlreadyToday + xp.finalXPAwarded)),
      totalXPRemainingToday: Math.max(0, 125 - (totalXPAlreadyToday + xp.finalXPAwarded)),
      newAchievements: newlyUnlocked,
    },
  });
};
