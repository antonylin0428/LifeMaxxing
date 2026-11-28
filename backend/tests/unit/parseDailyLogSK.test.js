'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { parseDailyLogSK } = require('../../lambdas/getFriendsFeed/parseDailyLogSK.js');

test('parses a once-a-day category SK', () => {
  assert.deepEqual(
    parseDailyLogSK('LOG#2026-11-14#FITNESS'),
    { date: '2026-11-14', categoryId: 'FITNESS' }
  );
});

test('parses a FOCUS SK, ignoring the trailing idempotency key', () => {
  assert.deepEqual(
    parseDailyLogSK('LOG#2026-11-14#FOCUS#9c1f-abcd'),
    { date: '2026-11-14', categoryId: 'FOCUS' }
  );
});

test('handles every known category prefix', () => {
  for (const cat of ['FITNESS', 'SCREEN_DISCIPLINE', 'FOCUS', 'PERSONAL_GOALS', 'REFLECTION', 'SPIRITUAL']) {
    assert.equal(parseDailyLogSK(`LOG#2026-01-01#${cat}`).categoryId, cat);
  }
});
