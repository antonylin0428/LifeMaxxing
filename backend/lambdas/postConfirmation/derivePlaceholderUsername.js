'use strict';

// Deliberately zero dependencies (not even the shared layer) so this stays
// importable directly from tests/unit, matching how rankLadder.js/xpRules.js
// are tested - index.js itself transitively requires the AWS SDK via
// lifemaxxing-shared, which only resolves inside the real Lambda runtime.

const USERNAME_RE = /^[a-zA-Z0-9_]{3,20}$/;

// Neither Google nor Apple ever populates Cognito's preferred_username
// attribute, and a federated user's own Cognito username (event.userName)
// looks like "Google_108234982734" or "SignInWithApple_001234.abcdef" - a
// real value Cognito needs internally, but not something anyone should see
// as their username in a friends list or leaderboard. Build a clean
// placeholder from their email instead; they can change it later from
// Edit Profile exactly like any other user.
function derivePlaceholderUsername(email, sub) {
  const emailLocalPart = typeof email === 'string' ? email.split('@')[0] : '';
  const base = emailLocalPart.toLowerCase().replace(/[^a-z0-9_]/g, '').slice(0, 14) || 'player';
  // Suffix from `sub` (always present, globally unique) rather than a
  // uniqueness-check query - no two accounts can collide on it.
  const suffix = sub.replace(/[^a-zA-Z0-9]/g, '').slice(-5).toLowerCase();
  const candidate = `${base}_${suffix}`;
  // Defensive only: the construction above always satisfies this, but a
  // trigger that silently produces a username the rest of the app can't
  // ever validate against on a later change is worse than a 1-line
  // fallback. A failed match here means `sub`'s charset assumption changed.
  return USERNAME_RE.test(candidate) ? candidate : `player_${Date.now().toString().slice(-8)}`;
}

module.exports = { derivePlaceholderUsername };
