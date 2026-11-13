'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { derivePlaceholderUsername } = require('../../lambdas/postConfirmation/derivePlaceholderUsername.js');

// Covers the placeholder-username generator introduced for federated
// (Apple/Google) sign-ups, which never populate Cognito's
// preferred_username attribute. Getting this wrong means every new social
// user either gets an ugly "Google_108234982734"-style username or, worse,
// a value that fails the exact same USERNAME_RE used later by
// updateProfile.js when they try to change it.
const USERNAME_RE = /^[a-zA-Z0-9_]{3,20}$/;

test('derives a clean, valid username from a normal email', () => {
  const username = derivePlaceholderUsername('jane.doe@gmail.com', 'abcd1234-ef56-7890-ab12-cd34ef567890');
  assert.match(username, USERNAME_RE);
  assert.ok(username.startsWith('janedoe_'), `expected to start with "janedoe_", got "${username}"`);
});

test('strips characters the username regex disallows (dots, plus-addressing, etc.)', () => {
  const username = derivePlaceholderUsername('j.a.n.e+test@icloud.com', 'sub-value-00000-11111');
  assert.match(username, USERNAME_RE);
});

test('falls back to "player" when the email local-part sanitizes to nothing', () => {
  const username = derivePlaceholderUsername('...@icloud.com', 'sub-00000-aaaaa');
  assert.match(username, USERNAME_RE);
  assert.ok(username.startsWith('player_'));
});

test('handles a missing/undefined email (Apple without the email scope granted)', () => {
  const username = derivePlaceholderUsername(undefined, 'sub-00000-bbbbb');
  assert.match(username, USERNAME_RE);
  assert.ok(username.startsWith('player_'));
});

test('two different accounts never collide, even with the same email local-part', () => {
  const a = derivePlaceholderUsername('jane@gmail.com', 'aaaaaaaa-1111-1111-1111-111111111111');
  const b = derivePlaceholderUsername('jane@gmail.com', 'bbbbbbbb-2222-2222-2222-222222222222');
  assert.notEqual(a, b);
});

test('never exceeds the 20-character username limit', () => {
  const username = derivePlaceholderUsername(
    'a-very-long-email-local-part-that-keeps-going@example.com',
    'sub-ccccc-ddddd'
  );
  assert.ok(username.length <= 20, `"${username}" is ${username.length} chars`);
  assert.match(username, USERNAME_RE);
});
