'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
  validateTitle,
  normalizeTitle,
  validateOptionalText,
  normalizeOptionalText,
  canActivateAnotherGoal,
  requiresDedicatedCheckIn,
  MAX_ACTIVE_GOALS,
  MAX_TITLE_LENGTH,
  MAX_DESCRIPTION_LENGTH,
} = require('../../layers/shared/nodejs/node_modules/lifemaxxing-shared/personalGoalRules');

test('an empty or whitespace-only title is rejected', () => {
  assert.ok(validateTitle(normalizeTitle('')));
  assert.ok(validateTitle(normalizeTitle('   ')));
});

test('a title at the length limit is accepted, one character over is rejected', () => {
  const atLimit = 'x'.repeat(MAX_TITLE_LENGTH);
  const overLimit = 'x'.repeat(MAX_TITLE_LENGTH + 1);
  assert.equal(validateTitle(normalizeTitle(atLimit)), null);
  assert.ok(validateTitle(normalizeTitle(overLimit)));
});

test('an absent description is valid (it is optional)', () => {
  assert.equal(normalizeOptionalText(null), null);
  assert.equal(normalizeOptionalText(undefined), null);
  assert.equal(validateOptionalText(null, MAX_DESCRIPTION_LENGTH, 'description'), null);
});

test('a description over the length limit is rejected', () => {
  const overLimit = 'x'.repeat(MAX_DESCRIPTION_LENGTH + 1);
  assert.ok(validateOptionalText(normalizeOptionalText(overLimit), MAX_DESCRIPTION_LENGTH, 'description'));
});

test('a whitespace-only optional field normalizes to null, not an empty string', () => {
  assert.equal(normalizeOptionalText('   '), null);
});

test('a 5th active goal is rejected, a 4th is allowed', () => {
  assert.equal(canActivateAnotherGoal(4), true);
  assert.equal(canActivateAnotherGoal(MAX_ACTIVE_GOALS), false);
  assert.equal(canActivateAnotherGoal(MAX_ACTIVE_GOALS + 1), false);
});

// --- Legacy /tasks/complete bypass -----------------------------------------
//
// REGRESSION: before this check existed, a caller could hit the generic
// /tasks/complete endpoint directly with categoryId: "PERSONAL_GOALS" and
// earn that category's full daily XP without ever creating a goal or
// recording a single check-in - completely defeating the point of this
// feature. completeTask now rejects this categoryId outright; this pins
// the predicate it rejects on.

test('requiresDedicatedCheckIn is true for PERSONAL_GOALS', () => {
  assert.equal(requiresDedicatedCheckIn('PERSONAL_GOALS'), true);
});

test('requiresDedicatedCheckIn is false for every other real category', () => {
  for (const categoryId of ['FITNESS', 'SCREEN_DISCIPLINE', 'FOCUS', 'REFLECTION', 'SPIRITUAL']) {
    assert.equal(requiresDedicatedCheckIn(categoryId), false, `${categoryId} should not require a dedicated check-in`);
  }
});

test('requiresDedicatedCheckIn is false for garbage input (fails closed to "let isValidCategory reject it", not open)', () => {
  assert.equal(requiresDedicatedCheckIn('NOT_A_REAL_CATEGORY'), false);
  assert.equal(requiresDedicatedCheckIn(undefined), false);
});
