'use strict';

const { GetCommand, PutCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, todayString, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const COMMUNITY_FEED_TABLE = process.env.COMMUNITY_FEED_TABLE;

// Per-goal XP, assigned by the creator (updateCommunityGoals) - deliberately
// not xpRules.js's personal streak-multiplier curve, since community goals
// are creator-defined and vary wildly in difficulty (a daily "drink water"
// goal and a "run 10k" goal shouldn't scale the same way). Older goals saved
// before this existed don't have xpValue stored, hence the fallback.
const DEFAULT_GOAL_XP = 10;

function computeMetTarget(goal, numericValue) {
  if (goal.direction === 'at_most') return numericValue <= goal.targetValue;
  return numericValue >= goal.targetValue;
}

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const { communityId, goalId } = event.pathParameters ?? {};
  if (!communityId || !goalId) return http.badRequest('communityId and goalId path parameters required');

  let body;
  try { body = JSON.parse(event.body || '{}'); } catch { return http.badRequest('Invalid JSON'); }

  const [{ Item: membership }, { Item: goal }, { Item: user }] = await Promise.all([
    ddb.send(new GetCommand({
      TableName: TableNames.COMMUNITIES,
      Key: { PK: `COMMUNITY#${communityId}`, SK: `MEMBER#${userSub}` },
    })),
    ddb.send(new GetCommand({
      TableName: TableNames.COMMUNITIES,
      Key: { PK: `COMMUNITY#${communityId}`, SK: `GOAL#${goalId}` },
    })),
    ddb.send(new GetCommand({
      TableName: TableNames.USERS,
      Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    })),
  ]);

  if (!membership) return http.forbidden('Not a member of this community');
  if (!goal || goal.isActive === false) return http.notFound('Goal not found');

  const { photoS3Key, text, numericValue } = body;

  if ((goal.trackingType === 'photo' || goal.trackingType === 'both') && !photoS3Key) {
    return http.badRequest('photoS3Key is required for this goal');
  }
  if ((goal.trackingType === 'text' || goal.trackingType === 'both') && (!text || !text.trim())) {
    return http.badRequest('text is required for this goal');
  }
  if (text && text.length > 500) {
    return http.badRequest('text must be 500 characters or fewer');
  }
  if (goal.trackingType === 'numeric' && (typeof numericValue !== 'number' || !Number.isFinite(numericValue) || numericValue < 0)) {
    return http.badRequest('numericValue is required for this goal and must be a non-negative number');
  }

  const metTarget = goal.trackingType === 'numeric' ? computeMetTarget(goal, numericValue) : null;

  const date = todayString(user?.timezone);
  // TTL: 1 day - matches postCommunityPhoto/the S3 lifecycle rule on
  // community-feed/ photos. Applied uniformly (even to text-only goal
  // completions) so every community feed post has one consistent lifetime,
  // matching what getCommunityGoalFeed already shows (last 24h only).
  const ttl = Math.floor(Date.now() / 1000) + 24 * 60 * 60;

  // Conditional - this is the idempotency gate. Without it, re-tapping
  // "complete" on the same goal/day just silently overwrote the record and
  // (now that this awards XP below) would let anyone farm unlimited XP by
  // repeating the request.
  try {
    await ddb.send(new PutCommand({
      TableName: COMMUNITY_FEED_TABLE,
      Item: {
        PK: `COMMUNITY#${communityId}`,
        SK: `DATE#${date}#GOAL#${goalId}#USER#${userSub}`,
        communityId,
        goalId,
        userSub,
        date,
        ...(photoS3Key ? { photoS3Key } : {}),
        ...(text?.trim() ? { text: text.trim() } : {}),
        ...(goal.trackingType === 'numeric' ? { numericValue, metTarget } : {}),
        completedAt: new Date().toISOString(),
        ttl,
      },
      ConditionExpression: 'attribute_not_exists(PK) AND attribute_not_exists(SK)',
    }));
  } catch (err) {
    if (err.name === 'ConditionalCheckFailedException') {
      return http.conflict('This goal was already completed today');
    }
    throw err;
  }

  // Community XP lives on the MEMBER# row in a different table than the feed
  // write above, so this can't be one atomic transaction (same constraint
  // appleWebhook documents for its own two-table write) - the conditional
  // PutItem above is what's already prevented double-awarding by this point.
  // Numeric goals only award XP when the target is actually met; logging a
  // miss still gets a history entry, just no XP.
  const xpValue = goal.xpValue ?? DEFAULT_GOAL_XP;
  const awardsXP = goal.trackingType !== 'numeric' || metTarget === true;
  if (awardsXP) {
    await ddb.send(new UpdateCommand({
      TableName: TableNames.COMMUNITIES,
      Key: { PK: `COMMUNITY#${communityId}`, SK: `MEMBER#${userSub}` },
      UpdateExpression: 'ADD communityXP :xp',
      ExpressionAttributeValues: { ':xp': xpValue },
    }));
  }

  return http.ok({ completed: true, metTarget, xpAwarded: awardsXP ? xpValue : 0 });
};
