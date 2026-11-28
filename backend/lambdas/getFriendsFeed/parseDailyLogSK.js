'use strict';

// Zero dependencies, so this is directly testable from tests/unit the same
// way derivePlaceholderUsername.js and xpRules.js are - index.js itself
// requires the AWS SDK via lifemaxxing-shared, which only resolves inside
// the real Lambda runtime.

// DailyLogs SK shape (see completeTask/index.js): `LOG#<date>#<categoryId>`
// for once-a-day categories, `LOG#<date>#FOCUS#<idempotencyKey>` for FOCUS,
// which allows multiple sessions per day. Either way, the category is
// always the third '#'-delimited segment.
function parseDailyLogSK(sk) {
  const parts = sk.split('#');
  return { date: parts[1], categoryId: parts[2] };
}

module.exports = { parseDailyLogSK };
