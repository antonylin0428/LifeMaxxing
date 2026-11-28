'use strict';

// Friends Activity Feed: text-only completion notifications ("Alex completed
// Fitness"), never photos. This used to be a Fitness-only photo feed (see
// git history) - the paid Community Groups feature (getCommunityFeed /
// getCommunityGoalFeed, separate Lambdas and separate S3 prefix) is the only
// place photos are shown now. Do not reintroduce photo URLs here.

const { QueryCommand, BatchGetCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, todayString, http, dynamo } = require('lifemaxxing-shared');
const { parseDailyLogSK } = require('./parseDailyLogSK');

const { ddb, TableNames } = dynamo;

// Returns ISO date string N days before today (UTC)
function daysAgo(n) {
  const d = new Date();
  d.setUTCDate(d.getUTCDate() - n);
  return d.toISOString().slice(0, 10);
}

exports.handler = async (event) => {
  let userSub;
  try {
    userSub = getUserSub(event);
  } catch {
    return http.unauthorized('Missing or invalid identity claim');
  }

  // 1. Get the user's friends. This is the only "whose data can I touch"
  // list used anywhere below - there is no code path that accepts a
  // client-supplied user id to scope a read.
  const friendshipsRes = await ddb.send(new QueryCommand({
    TableName: TableNames.FRIENDSHIPS,
    KeyConditionExpression: 'PK = :pk',
    ExpressionAttributeValues: { ':pk': `USER#${userSub}` },
  }));
  const friendSubs = (friendshipsRes.Items || []).map(item => item.SK.replace('FRIEND#', ''));
  const allSubs = [...new Set([userSub, ...friendSubs])];

  // 2. Profiles - needed for username display and the privacy filter below.
  const profileKeys = allSubs.map(sub => ({ PK: `USER#${sub}`, SK: 'PROFILE' }));
  const profileRes = await ddb.send(new BatchGetCommand({
    RequestItems: {
      [TableNames.USERS]: {
        Keys: profileKeys,
        ProjectionExpression: 'PK, username, shareActivityWithFriends',
      },
    },
  }));
  const userMap = {};
  for (const p of (profileRes.Responses?.[TableNames.USERS] || [])) {
    userMap[p.PK] = p;
  }

  // Absence of the field means "sharing" (default-on, see updateProfile) -
  // only an explicit false opts a person out, so existing accounts need no
  // backfill migration. This only ever hides OTHERS' view of you - it never
  // hides your own activity from your own feed.
  const allowedSubs = allSubs.filter(sub =>
    sub === userSub || userMap[`USER#${sub}`]?.shareActivityWithFriends !== false
  );

  if (allowedSubs.length === 0) {
    return http.ok([]);
  }

  // 3. Every category (not just FITNESS - that was the old photo feed's
  // scope) in the last 7 days. Each DailyLogs row is already a complete,
  // idempotent "this exact completion happened once" record (that's what
  // completeTask's conditional Put enforces), so it doubles as the activity
  // log directly - no separate event table needed.
  const rangeStart = daysAgo(7);
  const today = todayString();

  const logQueries = allowedSubs.map(sub =>
    ddb.send(new QueryCommand({
      TableName: TableNames.DAILY_LOGS,
      KeyConditionExpression: 'PK = :pk AND SK BETWEEN :start AND :end',
      ExpressionAttributeValues: {
        ':pk': `USER#${sub}`,
        ':start': `LOG#${rangeStart}`,
        ':end': `LOG#${today}~`,
      },
    })).then(res => ({ sub, items: res.Items || [] }))
  );
  const logResults = await Promise.all(logQueries);

  const activities = logResults.flatMap(({ sub, items }) =>
    items.map(item => {
      const { categoryId } = parseDailyLogSK(item.SK);
      const u = userMap[`USER#${sub}`] || {};
      return {
        sub,
        username: u.username || 'Unknown',
        categoryId,
        completedAt: item.completedAtServerTime,
        // Only FOCUS sessions carry a duration - lets the feed say "25m
        // Focus session" instead of just "Focus", when we have it. Older
        // rows written before this field existed simply omit it.
        ...(categoryId === 'FOCUS' && typeof item.durationSeconds === 'number'
          ? { durationSeconds: item.durationSeconds }
          : {}),
      };
    })
  );

  // Newest first.
  activities.sort((a, b) => b.completedAt.localeCompare(a.completedAt));

  return http.ok(activities);
};
