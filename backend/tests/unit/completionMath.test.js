'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
  computeCompletionUpdate,
  evaluateAchievements,
  restorableCategoryStatsFields,
  shouldDecrementActiveDaysOnReversal,
  buildPersonalGoalGateTransactItem,
} = require('../../layers/shared/nodejs/node_modules/lifemaxxing-shared/completionMath');

const baseUser = {
  totalXP: 0,
  totalXPToday: 0,
  totalXPTodayDate: null,
  rank: 'LOW_TIER_NORMIE_1',
  rankIndex: 0,
  activeDaysAllTime: 0,
  activeDaysLast30: 0,
  activeDaysLast60: 0,
  eliteWeeksCount: 0,
};

const zeroCategoryStats = {
  currentStreak: 0,
  longestStreak: 0,
  lastCompletedDate: null,
  categoryXPToday: 0,
  lastXPDate: null,
};

test('first-ever completion of a category starts the streak at 1', () => {
  const result = computeCompletionUpdate({
    categoryId: 'PERSONAL_GOALS',
    categoryStats: zeroCategoryStats,
    user: baseUser,
    serverDate: '2026-01-01',
  });
  assert.equal(result.newStreak, 1);
  assert.equal(result.xp.finalXPAwarded, 10); // PERSONAL_GOALS base XP, no multiplier yet
  assert.equal(result.isFirstActivityToday, true);
  assert.equal(result.newActiveDaysAllTime, 1);
});

test('a one-day gap since the last completion extends the streak', () => {
  const result = computeCompletionUpdate({
    categoryId: 'PERSONAL_GOALS',
    categoryStats: { ...zeroCategoryStats, currentStreak: 6, longestStreak: 6, lastCompletedDate: '2026-01-06' },
    user: baseUser,
    serverDate: '2026-01-07',
  });
  assert.equal(result.newStreak, 7);
  assert.equal(result.xp.multiplier, 1.30);
});

test('a multi-day gap breaks the streak back to 1 for Personal Goals (not rest-day eligible)', () => {
  const result = computeCompletionUpdate({
    categoryId: 'PERSONAL_GOALS',
    categoryStats: { ...zeroCategoryStats, currentStreak: 10, longestStreak: 10, lastCompletedDate: '2026-01-01' },
    user: baseUser,
    serverDate: '2026-01-04', // 3-day gap
  });
  assert.equal(result.newStreak, 1);
});

test('a one-day planned rest gap does not break a Fitness streak (rest-day eligible)', () => {
  const result = computeCompletionUpdate({
    categoryId: 'FITNESS',
    categoryStats: { ...zeroCategoryStats, currentStreak: 10, longestStreak: 10, lastCompletedDate: '2026-01-01' },
    user: baseUser,
    serverDate: '2026-01-03', // 2-day gap, within Fitness's 1-rest-day grace
  });
  assert.equal(result.newStreak, 11);
});

test('a second category completion the same day does not re-bump activeDaysAllTime', () => {
  const result = computeCompletionUpdate({
    categoryId: 'PERSONAL_GOALS',
    categoryStats: zeroCategoryStats,
    user: { ...baseUser, totalXPToday: 30, totalXPTodayDate: '2026-01-01', activeDaysAllTime: 5 },
    serverDate: '2026-01-01',
  });
  assert.equal(result.isFirstActivityToday, false);
  assert.equal(result.newActiveDaysAllTime, 5);
});

test('newTotalXP and newRank reflect the awarded XP being added to the prior total', () => {
  const result = computeCompletionUpdate({
    categoryId: 'PERSONAL_GOALS',
    categoryStats: zeroCategoryStats,
    user: { ...baseUser, totalXP: 95 },
    serverDate: '2026-01-01',
  });
  assert.equal(result.newTotalXP, 105); // 95 + 10 base XP, day-1 streak = no multiplier
  assert.equal(result.newRank.key, 'LOW_TIER_NORMIE_2'); // crosses the 100-XP threshold
});

// evaluateAchievements takes ddb/QueryCommand as injected dependencies
// rather than importing '@aws-sdk/lib-dynamodb' itself, so this shared
// module stays free of any AWS SDK dependency (matching every other file
// in this layer) and these tests need no real AWS mocking - a fake
// send()/constructor pair is enough.
const fakeDdb = { send: async () => ({ Items: [] }) };
class FakeQueryCommand { constructor(params) { this.params = params; } }

test('evaluateAchievements grants streak-7 for any category hitting a 7-day streak, not just Fitness', async () => {
  const earned = await evaluateAchievements({
    ddb: fakeDdb,
    TableNames: { CATEGORY_STATS: 'unused' },
    QueryCommand: FakeQueryCommand,
    userSub: 'user-1',
    categoryId: 'PERSONAL_GOALS',
    newStreak: 7,
    newActiveDaysAllTime: 3,
    existingAchievements: [],
  });
  assert.deepEqual(earned, ['streak-7']);
});

test('evaluateAchievements never grants first-workout for a non-Fitness category', async () => {
  const earned = await evaluateAchievements({
    ddb: fakeDdb,
    TableNames: { CATEGORY_STATS: 'unused' },
    QueryCommand: FakeQueryCommand,
    userSub: 'user-1',
    categoryId: 'PERSONAL_GOALS',
    newStreak: 1,
    newActiveDaysAllTime: 1,
    existingAchievements: [],
  });
  assert.ok(!earned.includes('first-workout'));
});

test('evaluateAchievements does not re-grant an achievement the user already has', async () => {
  const earned = await evaluateAchievements({
    ddb: fakeDdb,
    TableNames: { CATEGORY_STATS: 'unused' },
    QueryCommand: FakeQueryCommand,
    userSub: 'user-1',
    categoryId: 'PERSONAL_GOALS',
    newStreak: 7,
    newActiveDaysAllTime: 1,
    existingAchievements: ['streak-7'],
  });
  assert.deepEqual(earned, []);
});

test('evaluateAchievements grants century-club once activeDaysAllTime reaches 100', async () => {
  const earned = await evaluateAchievements({
    ddb: fakeDdb,
    TableNames: { CATEGORY_STATS: 'unused' },
    QueryCommand: FakeQueryCommand,
    userSub: 'user-1',
    categoryId: 'PERSONAL_GOALS',
    newStreak: 1,
    newActiveDaysAllTime: 100,
    existingAchievements: [],
  });
  assert.ok(earned.includes('century-club'));
});

// --- Undo/reversal safety -------------------------------------------------
//
// These exist specifically because an earlier version of
// undoPersonalGoalCheckIn restored an *absolute* snapshot of CategoryStats
// and Users taken at award time. Users.totalXP/totalXPToday/
// activeDaysAllTime are shared across every category, so if any other
// category's completion happened between the check-in and its undo, that
// absolute restore silently erased it. The fix moved to *relative* deltas
// (subtract exactly what was awarded) plus a fresh rank recompute, and a
// *targeted* CategoryStats restore that never touches the streak-freeze
// fields owned by useStreakFreeze/weeklyMaintenance.

test('restorableCategoryStatsFields picks only the six completion-owned fields', () => {
  const snapshot = {
    currentStreak: 3, longestStreak: 5, lastCompletedDate: '2026-01-01',
    categoryXPToday: 10, lastXPDate: '2026-01-01', multiplierCache: 1.1,
    freezesAvailable: 1, freezesUsedThisWeek: 0, // must NOT survive the pick
  };
  const picked = restorableCategoryStatsFields(snapshot);
  assert.deepEqual(picked, {
    currentStreak: 3, longestStreak: 5, lastCompletedDate: '2026-01-01',
    categoryXPToday: 10, lastXPDate: '2026-01-01', multiplierCache: 1.1,
  });
  assert.ok(!('freezesAvailable' in picked));
  assert.ok(!('freezesUsedThisWeek' in picked));
});

test('a streak freeze used between award and undo is not clobbered by the restore', () => {
  // Snapshot taken BEFORE the freeze was used (freezesAvailable: 1).
  const snapshot = { currentStreak: 3, longestStreak: 5, lastCompletedDate: '2026-01-01', categoryXPToday: 10, lastXPDate: '2026-01-01', multiplierCache: 1.1, freezesAvailable: 1, freezesUsedThisWeek: 0 };
  const picked = restorableCategoryStatsFields(snapshot);
  // The real row now reflects a freeze used in between (freezesAvailable: 0).
  // Merging the picked fields on top of that current row (what the lambda's
  // targeted UpdateExpression effectively does) must leave the freeze usage intact.
  const currentRowAfterFreeze = { ...snapshot, freezesAvailable: 0, freezesUsedThisWeek: 1 };
  const result = { ...currentRowAfterFreeze, ...picked };
  assert.equal(result.freezesAvailable, 0);
  assert.equal(result.freezesUsedThisWeek, 1);
});

test('shouldDecrementActiveDaysOnReversal: only true when this was the day\'s only activity', () => {
  assert.equal(shouldDecrementActiveDaysOnReversal({ wasFirstActivityOfDay: true, hasOtherActivityToday: false }), true);
  assert.equal(shouldDecrementActiveDaysOnReversal({ wasFirstActivityOfDay: true, hasOtherActivityToday: true }), false);
  assert.equal(shouldDecrementActiveDaysOnReversal({ wasFirstActivityOfDay: false, hasOtherActivityToday: false }), false);
  assert.equal(shouldDecrementActiveDaysOnReversal({ wasFirstActivityOfDay: false, hasOtherActivityToday: true }), false);
});

test('REGRESSION: undoing an earlier completion must not erase a later, unrelated category\'s legitimately-awarded XP', () => {
  // 1) Personal Goals checks in first thing in the morning.
  const morningUser = { ...baseUser, totalXP: 100, totalXPToday: 0, totalXPTodayDate: null, activeDaysAllTime: 5 };
  const personalGoalsAward = computeCompletionUpdate({
    categoryId: 'PERSONAL_GOALS', categoryStats: zeroCategoryStats, user: morningUser, serverDate: '2026-01-01',
  });
  assert.equal(personalGoalsAward.xp.finalXPAwarded, 10);
  assert.equal(personalGoalsAward.isFirstActivityToday, true);

  // 2) Later that same day, Fitness completes too - this is the "other
  // category's legitimate activity happening between award and undo".
  const afternoonUser = {
    ...baseUser, totalXP: personalGoalsAward.newTotalXP, // 110
    totalXPToday: personalGoalsAward.totalXPAlreadyToday + personalGoalsAward.xp.finalXPAwarded, // 10
    totalXPTodayDate: '2026-01-01', activeDaysAllTime: personalGoalsAward.newActiveDaysAllTime, // 6
  };
  const fitnessAward = computeCompletionUpdate({
    categoryId: 'FITNESS', categoryStats: zeroCategoryStats, user: afternoonUser, serverDate: '2026-01-01',
  });
  assert.equal(fitnessAward.isFirstActivityToday, false); // correctly does not re-bump activeDaysAllTime
  const totalXPAfterBothAwards = fitnessAward.newTotalXP; // 110 + 30 = 140

  // 3) Now the user undoes the MORNING's Personal Goals check-in. The old,
  // buggy behavior would SET totalXP back to the pre-check-in snapshot
  // (100), erasing Fitness's legitimately-earned 30 XP entirely. The fix
  // instead subtracts exactly what Personal Goals awarded (10) from
  // whatever the CURRENT total is.
  const totalXPAfterReversal = totalXPAfterBothAwards - personalGoalsAward.xp.finalXPAwarded;
  assert.equal(totalXPAfterReversal, 130); // 140 - 10, NOT the old snapshot value of 100
  assert.notEqual(totalXPAfterReversal, morningUser.totalXP);

  // activeDaysAllTime must also survive: Fitness's own completion is what
  // makes today a genuinely active day, independent of Personal Goals being
  // undone - shouldDecrementActiveDaysOnReversal must say "don't decrement"
  // once Fitness's DailyLogs row means hasOtherActivityToday is true.
  assert.equal(
    shouldDecrementActiveDaysOnReversal({
      wasFirstActivityOfDay: personalGoalsAward.isFirstActivityToday,
      hasOtherActivityToday: true, // Fitness logged today too
    }),
    false
  );
});

test('REGRESSION: restorableCategoryStatsFields never leaves a field as plain `undefined` '
  + '(caught live: undoing a category\'s very-first-ever completion failed with a DynamoDB '
  + 'ValidationException because the zero-value snapshot had no multiplierCache key at all - '
  + 'removeUndefinedValues silently dropped it from the request while the UpdateExpression '
  + 'string still referenced it)', () => {
  // Deliberately omits multiplierCache, exactly like the real zero-value
  // CategoryStats fallback used for a category with no row yet.
  const incompleteSnapshot = {
    currentStreak: 0, longestStreak: 0, lastCompletedDate: null, categoryXPToday: 0, lastXPDate: null,
  };
  const picked = restorableCategoryStatsFields(incompleteSnapshot);
  assert.equal('multiplierCache' in picked, true, 'every restorable field must be present as a key');
  assert.notEqual(picked.multiplierCache, undefined, 'must be null, never undefined - DynamoDB strips undefined values');
  assert.equal(picked.multiplierCache, null);
  // Every other field must come through unchanged.
  assert.equal(picked.currentStreak, 0);
  assert.equal(picked.lastCompletedDate, null);
});

// --- Personal Goals XP gate reopening --------------------------------------
//
// REGRESSION: the XPGATE#<date> row is permanent (never deleted, even on
// undo - undoPersonalGoalCheckIn only ever flags it `reversed: true`). An
// earlier version of checkInPersonalGoal always built this row as a Put
// conditioned on attribute_not_exists, which only ever succeeds the FIRST
// time a gate is created for that date. After one undo, every later
// check-in attempt that same day - a redo on the same goal, checking a
// different goal, or a race with another device - hit the same Put, found
// the (reversed) row still there, and failed, so XP could never be awarded
// again for the rest of that day even though zero valid check-ins existed
// at that moment. The fix reads the existing gate first and reopens a
// reversed one via a conditioned Update instead of only ever Put-ing once.

const xpGateKey = { PK: 'USER#u1', SK: 'XPGATE#2026-01-01' };
const baseGateParams = {
  xpGateKey,
  goalId: 'goal-a',
  xpEventSK: 'EVENT#new',
  finalXPAwarded: 10,
  wasFirstActivityOfDay: true,
  previousCategoryStats: { currentStreak: 2 },
  nowIso: '2026-01-01T12:00:00.000Z',
  tableName: 'PersonalGoalsTable',
};

test('no existing gate (first check-in of the day) builds a conditioned Put', () => {
  const item = buildPersonalGoalGateTransactItem({ ...baseGateParams, existingGate: undefined });
  assert.ok(item.Put, 'must be a Put, not an Update, when the gate does not exist yet');
  assert.equal(item.Put.ConditionExpression, 'attribute_not_exists(PK) AND attribute_not_exists(SK)');
  assert.equal(item.Put.Item.reversed, false);
  assert.equal(item.Put.Item.finalXPAwarded, 10);
});

test('REGRESSION: a reversed gate is reopened via a conditioned Update, not a doomed-to-fail Put', () => {
  const existingGate = { ...xpGateKey, reversed: true, finalXPAwarded: 10, triggeringGoalId: 'goal-a' };
  const item = buildPersonalGoalGateTransactItem({
    ...baseGateParams,
    existingGate,
    goalId: 'goal-b', // redo happens on a different goal this time - must still work
    xpEventSK: 'EVENT#redo',
    finalXPAwarded: 13, // freshly computed for the redo, not the original award's amount
  });
  assert.ok(item.Update, 'must be an Update, not a Put, when a (possibly reversed) gate already exists');
  assert.equal(item.Update.ConditionExpression, 'reversed = :wasReversed');
  assert.equal(item.Update.ExpressionAttributeValues[':wasReversed'], true);
  assert.equal(item.Update.ExpressionAttributeValues[':notReversed'], false);
  // The redo's own freshly-computed values must win, not stale ones carried over.
  assert.equal(item.Update.ExpressionAttributeValues[':goalId'], 'goal-b');
  assert.equal(item.Update.ExpressionAttributeValues[':finalXPAwarded'], 13);
});

test('a still-active (not reversed) gate also builds an Update, which DynamoDB will correctly reject', () => {
  // Reachable in principle (e.g. a second goal checked in the same day
  // before this one ever got undone) - the real blocker in that case is
  // the DailyLogs conditional Put elsewhere in the same transaction, but
  // this item's own condition must independently fail too, never silently
  // re-grant XP by using reversed:false's falsy-ness as if it meant "ok".
  const existingGate = { ...xpGateKey, reversed: false };
  const item = buildPersonalGoalGateTransactItem({ ...baseGateParams, existingGate });
  assert.ok(item.Update);
  assert.notEqual(existingGate.reversed, item.Update.ExpressionAttributeValues[':wasReversed'],
    'the actual current value (false) must not match what the condition requires (true) - this transact item must fail at commit time');
});

test('REGRESSION: totalXPTodayDate must be cleared whenever activeDaysAllTime is decremented, '
  + 'or a same-day redo will wrongly think today already happened and skip restoring it', () => {
  // isFirstActivityToday (computeCompletionUpdate) is derived from
  // totalXPTodayDate - undoPersonalGoalCheckIn's reversal must clear it in
  // exactly the same cases shouldDecrementActiveDaysOnReversal says to
  // decrement activeDaysAllTime, or the two counters fall out of sync.
  const wasOnlyActivityToday = shouldDecrementActiveDaysOnReversal({ wasFirstActivityOfDay: true, hasOtherActivityToday: false });
  assert.equal(wasOnlyActivityToday, true);

  // Simulate the fixed reversal: totalXPTodayDate is removed alongside the
  // activeDaysAllTime decrement.
  const userAfterReversal = { ...baseUser, totalXP: 0, totalXPToday: 0, totalXPTodayDate: null, activeDaysAllTime: 0 };
  const redo = computeCompletionUpdate({
    categoryId: 'PERSONAL_GOALS', categoryStats: zeroCategoryStats, user: userAfterReversal, serverDate: '2026-01-01',
  });
  assert.equal(redo.isFirstActivityToday, true, 'a cleared totalXPTodayDate lets the redo correctly re-bump activeDaysAllTime');
  assert.equal(redo.newActiveDaysAllTime, 1);
});

// --- Full check-in/undo cycle simulation ---
//
// The tests above each check one decision in isolation. This one drives the
// same functions in the same order and with the same state threading the two
// lambdas actually use (computeCompletionUpdate -> buildPersonalGoalGateTransactItem
// -> apply award, then shouldDecrementActiveDaysOnReversal -> restorableCategoryStatsFields
// -> apply reversal), across several same-day cycles, to catch drift that only
// shows up after repetition - a single-cycle test can't. It does not call AWS;
// see this file's own module doc comment for why no AWS mocking exists in this
// repo at all. A check-in/undo "step" here is a faithful transcription of the
// real lambda's logic, not a re-derivation of it, so a bug in the lambda's
// orchestration (as opposed to in these shared functions themselves) would not
// necessarily be caught here.

function simulateCheckIn({ user, categoryStats, gate, serverDate, goalId, xpEventSK }) {
  const result = computeCompletionUpdate({ categoryId: 'PERSONAL_GOALS', categoryStats, user, serverDate });
  const transactItem = buildPersonalGoalGateTransactItem({
    existingGate: gate,
    xpGateKey: { PK: 'USER#u1', SK: `XPGATE#${serverDate}` },
    goalId,
    xpEventSK,
    finalXPAwarded: result.xp.finalXPAwarded,
    wasFirstActivityOfDay: result.isFirstActivityToday,
    previousCategoryStats: { ...categoryStats },
    nowIso: `${serverDate}T00:00:00.000Z`,
    tableName: 'PersonalGoalsTable',
  });
  // Mirrors the real DynamoDB ConditionExpression each transact item carries.
  if (transactItem.Put) {
    assert.ok(!gate, 'a Put must only ever be attempted when no gate row exists yet');
    gate = { ...transactItem.Put.Item };
  } else {
    assert.ok(gate && gate.reversed === true, 'an Update must only ever be attempted on a reversed gate');
    gate = {
      ...gate,
      triggeringGoalId: goalId,
      xpEventSK,
      finalXPAwarded: result.xp.finalXPAwarded,
      wasFirstActivityOfDay: result.isFirstActivityToday,
      previousCategoryStats: { ...categoryStats },
      reversed: false,
    };
  }

  const newCategoryStats = {
    ...categoryStats,
    currentStreak: result.newStreak,
    longestStreak: Math.max(categoryStats.longestStreak || 0, result.newStreak),
    lastCompletedDate: serverDate,
    categoryXPToday: result.categoryXPAlreadyToday + result.xp.finalXPAwarded,
    lastXPDate: serverDate,
    multiplierCache: result.xp.multiplier,
  };
  const newUser = {
    ...user,
    totalXP: result.newTotalXP,
    totalXPToday: result.totalXPAlreadyToday + result.xp.finalXPAwarded,
    totalXPTodayDate: serverDate,
    rank: result.newRank.key,
    rankIndex: result.newRank.rankIndex,
    activeDaysAllTime: result.newActiveDaysAllTime,
  };
  return { user: newUser, categoryStats: newCategoryStats, gate, xpAwarded: result.xp.finalXPAwarded };
}

function simulateUndo({ user, gate, hasOtherActivityToday = false }) {
  assert.ok(gate && gate.reversed === false, 'undo must only be attempted on an active (not already-reversed) gate');
  const shouldDecrement = shouldDecrementActiveDaysOnReversal({
    wasFirstActivityOfDay: gate.wasFirstActivityOfDay,
    hasOtherActivityToday,
  });
  const restoredCategoryStats = restorableCategoryStatsFields(gate.previousCategoryStats);
  const newUser = {
    ...user,
    totalXP: user.totalXP - gate.finalXPAwarded,
    totalXPToday: user.totalXPToday - gate.finalXPAwarded,
    totalXPTodayDate: shouldDecrement ? null : user.totalXPTodayDate,
    activeDaysAllTime: user.activeDaysAllTime - (shouldDecrement ? 1 : 0),
  };
  const newGate = { ...gate, reversed: true };
  return { user: newUser, categoryStats: restoredCategoryStats, gate: newGate };
}

test('REGRESSION: three same-day check-in/undo cycles followed by one standing check-in '
  + 'net to exactly the same totals as a single clean check-in - no drift, no double-award', () => {
  const serverDate = '2026-01-01';
  let user = { ...baseUser };
  let categoryStats = { ...zeroCategoryStats };
  let gate;

  // Cycle 1: check in, then undo.
  ({ user, categoryStats, gate } = simulateCheckIn({
    user, categoryStats, gate, serverDate, goalId: 'goal-a', xpEventSK: 'evt-1',
  }));
  assert.equal(user.totalXP, 10);
  assert.equal(user.activeDaysAllTime, 1);
  ({ user, categoryStats, gate } = simulateUndo({ user, gate }));
  assert.equal(user.totalXP, 0, 'undo must fully reverse the awarded XP');
  assert.equal(user.activeDaysAllTime, 0, 'undo must fully reverse the day counter');
  assert.equal(user.totalXPTodayDate, null);

  // Cycle 2: a DIFFERENT goal checks in (redo on the now-reversed gate), then undo again.
  ({ user, categoryStats, gate } = simulateCheckIn({
    user, categoryStats, gate, serverDate, goalId: 'goal-b', xpEventSK: 'evt-2',
  }));
  assert.equal(user.totalXP, 10, 'the redo must re-award the same amount, not stack on top of the first');
  assert.equal(user.activeDaysAllTime, 1);
  assert.equal(categoryStats.currentStreak, 1, 'the streak must recompute the same way each clean redo, not keep climbing');
  ({ user, categoryStats, gate } = simulateUndo({ user, gate }));
  assert.equal(user.totalXP, 0);
  assert.equal(user.activeDaysAllTime, 0);

  // Cycle 3: check in again and leave it standing (no further undo).
  ({ user, categoryStats, gate } = simulateCheckIn({
    user, categoryStats, gate, serverDate, goalId: 'goal-a', xpEventSK: 'evt-3',
  }));

  // After two full undone cycles, the final standing state must be
  // indistinguishable from a single clean check-in on a fresh user - not
  // merely "not corrupted", but exactly equal.
  const singleCleanCheckIn = simulateCheckIn({
    user: { ...baseUser }, categoryStats: { ...zeroCategoryStats }, gate: undefined,
    serverDate, goalId: 'goal-a', xpEventSK: 'evt-single',
  });
  assert.equal(user.totalXP, singleCleanCheckIn.user.totalXP);
  assert.equal(user.activeDaysAllTime, singleCleanCheckIn.user.activeDaysAllTime);
  assert.equal(categoryStats.currentStreak, singleCleanCheckIn.categoryStats.currentStreak);
  assert.equal(categoryStats.longestStreak, singleCleanCheckIn.categoryStats.longestStreak);
  assert.equal(user.rank, singleCleanCheckIn.user.rank);
  assert.equal(gate.reversed, false);
});

test('REGRESSION: undoing Personal Goals XP must not decrement activeDaysAllTime when a '
  + 'DIFFERENT category was also active today - that counter is a cross-category fact, '
  + 'not owned by whichever one completion happened to be first', () => {
  // Note: this only exercises the shouldDecrementActiveDaysOnReversal call
  // inside the reversal itself. It's a separate, earlier check in the real
  // lambda - whether any OTHER *goal* is still checked in today - that
  // decides whether a reversal is attempted at all (a DynamoDB Query over
  // this goal's sibling goals, not a shared pure function), so that part of
  // the real undo flow is not exercised by this in-memory simulation.
  const serverDate = '2026-01-01';
  let user = { ...baseUser };
  let categoryStats = { ...zeroCategoryStats };
  let gate;
  ({ user, categoryStats, gate } = simulateCheckIn({
    user, categoryStats, gate, serverDate, goalId: 'goal-a', xpEventSK: 'evt-1',
  }));

  const result = simulateUndo({ user, gate, hasOtherActivityToday: true });
  assert.equal(result.user.activeDaysAllTime, 1,
    'activeDaysAllTime must stay intact when another category logged activity today too');
});
