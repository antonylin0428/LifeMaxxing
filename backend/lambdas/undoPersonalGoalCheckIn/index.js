'use strict';

const {
  GetCommand,
  DeleteCommand,
  QueryCommand,
  TransactWriteCommand,
  UpdateCommand,
} = require('@aws-sdk/lib-dynamodb');
const {
  getUserSub,
  todayString,
  computeRank,
  restorableCategoryStatsFields,
  shouldDecrementActiveDaysOnReversal,
  http,
  dynamo,
} = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const PERSONAL_GOALS_TABLE = TableNames.PERSONAL_GOALS;
const CATEGORY_ID = 'PERSONAL_GOALS';

// Reverses today's check-in on one goal. If no other active goal is still
// checked in today, also reverses the category-level XP/streak/rank.
//
// Users.totalXP/totalXPToday/activeDaysAllTime are shared across every
// category, so they're reversed by subtracting the exact delta this
// check-in applied (ADD ... with a negative value) rather than restoring
// an absolute snapshot - any other category's legitimate completion
// between the check-in and this undo keeps its own contribution intact
// either way. rank/rankIndex are derived from totalXP, so they're
// recomputed fresh from the post-reversal totals, never restored from a
// stale cached value.
exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const goalId = event.pathParameters?.goalId;
  if (!goalId) return http.badRequest('goalId path parameter required');

  const { Item: user } = await ddb.send(new GetCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
  }));
  if (!user) return http.notFound('User profile not found');
  const serverDate = todayString(user.timezone);

  const checkInKey = { PK: `USER#${userSub}`, SK: `CHECKIN#${goalId}#${serverDate}` };
  try {
    await ddb.send(new DeleteCommand({
      TableName: PERSONAL_GOALS_TABLE,
      Key: checkInKey,
      ConditionExpression: 'attribute_exists(PK)',
    }));
  } catch (err) {
    if (err.name === 'ConditionalCheckFailedException') return http.notFound('No check-in recorded today for this goal');
    throw err;
  }

  // Recompute the goal's own cached lastCheckInDate now that today's entry
  // is gone - it must revert to whatever the *previous* check-in was, not
  // just be cleared, since the goal may well have a longer history than
  // just today. A cheap single-item descending query gives the new most
  // recent date (or none) directly.
  const { Items: remainingCheckIns = [] } = await ddb.send(new QueryCommand({
    TableName: PERSONAL_GOALS_TABLE,
    KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
    ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': `CHECKIN#${goalId}#` },
    ScanIndexForward: false,
    Limit: 1,
  }));
  const newLastCheckInDate = remainingCheckIns[0]?.date ?? null;
  await ddb.send(new UpdateCommand({
    TableName: PERSONAL_GOALS_TABLE,
    Key: { PK: `USER#${userSub}`, SK: `GOAL#${goalId}` },
    ...(newLastCheckInDate
      ? { UpdateExpression: 'SET lastCheckInDate = :d', ExpressionAttributeValues: { ':d': newLastCheckInDate } }
      : { UpdateExpression: 'REMOVE lastCheckInDate' }),
  }));

  // Does any OTHER active goal still have a check-in today? If so, the
  // category stays complete and no XP reversal happens.
  const { Items: allGoals = [] } = await ddb.send(new QueryCommand({
    TableName: PERSONAL_GOALS_TABLE,
    KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
    ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': 'GOAL#' },
  }));
  const otherActiveGoalIds = allGoals
    .filter((g) => g.status === 'active' && g.goalId !== goalId)
    .map((g) => g.goalId);

  for (const otherId of otherActiveGoalIds) {
    const { Item } = await ddb.send(new GetCommand({
      TableName: PERSONAL_GOALS_TABLE,
      Key: { PK: `USER#${userSub}`, SK: `CHECKIN#${otherId}#${serverDate}` },
    }));
    if (Item) {
      return http.ok({ goalId, date: serverDate, checkedIn: false, xpReconciled: false });
    }
  }

  // No goal is checked in today anymore - attempt the reversal, but only if
  // today's XP actually came from a goal check-in (the XPGATE snapshot only
  // exists on that path - a stale client's plain /tasks/complete call is
  // now rejected outright for this category, but any historical row from
  // before that fix has no snapshot to reverse, so it's left alone).
  const xpGateKey = { PK: `USER#${userSub}`, SK: `XPGATE#${serverDate}` };
  const { Item: xpGate } = await ddb.send(new GetCommand({ TableName: PERSONAL_GOALS_TABLE, Key: xpGateKey }));
  if (!xpGate || xpGate.reversed) {
    return http.ok({ goalId, date: serverDate, checkedIn: false, xpReconciled: false });
  }

  const { previousCategoryStats, xpEventSK, finalXPAwarded, wasFirstActivityOfDay } = xpGate;

  // Did any OTHER category also log activity today? If so, today is still
  // a genuinely active day regardless of this one reversal, so
  // activeDaysAllTime must not be decremented - that counter is a
  // cross-category fact, not something this one category's completion owns.
  const { Items: todaysLogs = [] } = await ddb.send(new QueryCommand({
    TableName: TableNames.DAILY_LOGS,
    KeyConditionExpression: 'PK = :pk AND SK BETWEEN :start AND :end',
    ExpressionAttributeValues: {
      ':pk': `USER#${userSub}`,
      ':start': `LOG#${serverDate}#`,
      ':end': `LOG#${serverDate}#~`,
    },
  }));
  const hasOtherActivityToday = todaysLogs.some((log) => log.SK !== `LOG#${serverDate}#${CATEGORY_ID}`);
  const shouldDecrementActiveDays = shouldDecrementActiveDaysOnReversal({ wasFirstActivityOfDay, hasOtherActivityToday });
  const categoryStatsRestore = restorableCategoryStatsFields(previousCategoryStats);

  const nowIso = new Date().toISOString();

  try {
    await ddb.send(new TransactWriteCommand({
      TransactItems: [
        {
          Delete: {
            TableName: TableNames.DAILY_LOGS,
            Key: { PK: `USER#${userSub}`, SK: `LOG#${serverDate}#${CATEGORY_ID}` },
            ConditionExpression: 'attribute_exists(PK)',
          },
        },
        {
          Delete: {
            TableName: TableNames.XP_EVENTS,
            Key: { PK: `USER#${userSub}`, SK: xpEventSK },
          },
        },
        {
          Update: {
            TableName: TableNames.CATEGORY_STATS,
            Key: { PK: `USER#${userSub}`, SK: `CATEGORY#${CATEGORY_ID}` },
            UpdateExpression: 'SET currentStreak = :cs, longestStreak = :ls, lastCompletedDate = :lcd, '
              + 'categoryXPToday = :cxp, lastXPDate = :lxd, multiplierCache = :mc',
            ExpressionAttributeValues: {
              ':cs': categoryStatsRestore.currentStreak,
              ':ls': categoryStatsRestore.longestStreak,
              ':lcd': categoryStatsRestore.lastCompletedDate,
              ':cxp': categoryStatsRestore.categoryXPToday,
              ':lxd': categoryStatsRestore.lastXPDate,
              ':mc': categoryStatsRestore.multiplierCache,
            },
          },
        },
        {
          Update: {
            TableName: TableNames.USERS,
            Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
            // totalXPTodayDate is only cleared when this was genuinely the
            // day's only activity (same condition as the activeDaysAllTime
            // decrement) - computeCompletionUpdate derives isFirstActivityToday
            // from totalXPTodayDate, so leaving it stuck on today's date would
            // make a same-day redo wrongly think today's activity already
            // happened and skip re-incrementing activeDaysAllTime, even though
            // the ADD below just decremented it.
            UpdateExpression: 'ADD totalXP :negXP, totalXPToday :negXP'
              + (shouldDecrementActiveDays ? ', activeDaysAllTime :negOne' : '')
              + (shouldDecrementActiveDays ? ' REMOVE totalXPTodayDate' : ''),
            ExpressionAttributeValues: {
              ':negXP': -finalXPAwarded,
              ...(shouldDecrementActiveDays ? { ':negOne': -1 } : {}),
            },
          },
        },
      ],
    }));
  } catch (err) {
    console.error('undoPersonalGoalCheckIn reversal transaction failed', err);
    return http.serverError();
  }

  // Rank is derived from totalXP, so it's recomputed fresh from the
  // post-reversal row rather than restored from any pre-award snapshot -
  // a snapshot could be stale if another category's completion changed
  // totalXP in between. A strongly consistent read guarantees this sees
  // the ADD above, not an eventually-consistent stale copy.
  const { Item: freshUser } = await ddb.send(new GetCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    ConsistentRead: true,
  }));
  const newRank = computeRank({
    totalXP: freshUser.totalXP ?? 0,
    activeDaysLast30: freshUser.activeDaysLast30 || 0,
    activeDaysLast60: freshUser.activeDaysLast60 || 0,
    categoryStreakDays: [categoryStatsRestore.currentStreak ?? 0],
    eliteWeeksCount: freshUser.eliteWeeksCount || 0,
  });
  try {
    await ddb.send(new UpdateCommand({
      TableName: TableNames.USERS,
      Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
      UpdateExpression: 'SET #rank = :rankLabel, rankIndex = :rankIndex, updatedAt = :now',
      ExpressionAttributeNames: { '#rank': 'rank' },
      ExpressionAttributeValues: { ':rankLabel': newRank.key, ':rankIndex': newRank.rankIndex, ':now': nowIso },
    }));
  } catch (err) {
    // Rank is a cached/derived display value (dailyMaintenance already
    // recomputes it nightly for every user) - failing to refresh it here
    // immediately is not fatal to the XP reversal that already committed.
    console.error('rank recompute after undo failed', err);
  }

  // Flag the gate as reversed (non-blocking) - this row is never deleted.
  // A later check-in today reopens it via a conditioned Update (see
  // buildPersonalGoalGateTransactItem/checkInPersonalGoal), so XP can be
  // re-earned exactly once; it's this flag, not the row's existence, that
  // anti-replay now depends on. Previously-granted achievements are
  // deliberately NOT revoked here (one-way in spirit, matching the rest of
  // the app).
  try {
    await ddb.send(new UpdateCommand({
      TableName: PERSONAL_GOALS_TABLE,
      Key: xpGateKey,
      UpdateExpression: 'SET reversed = :true, reversedAt = :now',
      ExpressionAttributeValues: { ':true': true, ':now': nowIso },
    }));
  } catch (err) {
    console.error('failed to flag XPGATE as reversed', err);
  }

  return http.ok({ goalId, date: serverDate, checkedIn: false, xpReconciled: true });
};
