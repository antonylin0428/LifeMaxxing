'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
  computeCompletionUpdate,
  evaluateAchievements,
  restorableCategoryStatsFields,
  shouldDecrementActiveDaysOnReversal,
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
