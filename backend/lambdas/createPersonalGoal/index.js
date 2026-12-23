'use strict';

const { QueryCommand, PutCommand, TransactWriteCommand } = require('@aws-sdk/lib-dynamodb');
const { randomUUID } = require('node:crypto');
const {
  getUserSub,
  http,
  dynamo,
  normalizeTitle,
  validateTitle,
  normalizeOptionalText,
  validateOptionalText,
  validateAndNormalizeMilestones,
  MAX_DESCRIPTION_LENGTH,
  MAX_ACTIVE_GOALS,
} = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const PERSONAL_GOALS_TABLE = TableNames.PERSONAL_GOALS;

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  let body;
  try { body = JSON.parse(event.body || '{}'); } catch { return http.badRequest('Request body must be valid JSON'); }

  const title = normalizeTitle(body.title);
  const titleError = validateTitle(title);
  if (titleError) return http.badRequest(titleError);

  const description = normalizeOptionalText(body.description);
  const descriptionError = validateOptionalText(description, MAX_DESCRIPTION_LENGTH, 'description');
  if (descriptionError) return http.badRequest(descriptionError);

  // Optional, so "create a goal with just a title" (the spec's required
  // minimum) still works with nothing else in the request body.
  const { error: milestonesError, milestones } = validateAndNormalizeMilestones(body.milestones ?? []);
  if (milestonesError) return http.badRequest(milestonesError);

  const { Items: existingGoals = [] } = await ddb.send(new QueryCommand({
    TableName: PERSONAL_GOALS_TABLE,
    KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
    ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': 'GOAL#' },
  }));
  const activeCount = existingGoals.filter((g) => g.status === 'active').length;
  if (activeCount >= MAX_ACTIVE_GOALS) {
    return http.conflict(`You can have at most ${MAX_ACTIVE_GOALS} active goals - archive or complete one first`);
  }

  const goalId = randomUUID();
  const nowIso = new Date().toISOString();
  const maxOrder = existingGoals.reduce((max, g) => Math.max(max, g.order ?? 0), -1);
  const order = maxOrder + 1;

  const metaKey = { PK: `USER#${userSub}`, SK: 'META' };
  // Lazily seed the active-goal counter from this request's own
  // authoritative Query above, the first time this runs for a user who
  // predates the counter - idempotent (another concurrent request winning
  // the seed is fine, the transaction below enforces the cap against
  // whatever ends up there either way). See updatePersonalGoal for the
  // other activation path that shares this same counter.
  try {
    await ddb.send(new PutCommand({
      TableName: PERSONAL_GOALS_TABLE,
      Item: { ...metaKey, activeGoalCount: activeCount },
      ConditionExpression: 'attribute_not_exists(PK)',
    }));
  } catch (err) {
    if (err.name !== 'ConditionalCheckFailedException') throw err;
  }

  try {
    await ddb.send(new TransactWriteCommand({
      TransactItems: [
        {
          Put: {
            TableName: PERSONAL_GOALS_TABLE,
            Item: {
              PK: `USER#${userSub}`,
              SK: `GOAL#${goalId}`,
              goalId,
              title,
              description,
              status: 'active',
              order,
              milestones,
              createdAt: nowIso,
              updatedAt: nowIso,
            },
          },
        },
        {
          // The real cap enforcement - atomic with the goal write above,
          // so two concurrent creates can never both pass the way the
          // plain activeCount check above (Query-then-compare) could.
          Update: {
            TableName: PERSONAL_GOALS_TABLE,
            Key: metaKey,
            UpdateExpression: 'ADD activeGoalCount :one',
            ConditionExpression: 'attribute_not_exists(activeGoalCount) OR activeGoalCount < :five',
            ExpressionAttributeValues: { ':one': 1, ':five': MAX_ACTIVE_GOALS },
          },
        },
      ],
    }));
  } catch (err) {
    if (err.name === 'TransactionCanceledException') {
      return http.conflict(`You can have at most ${MAX_ACTIVE_GOALS} active goals - archive or complete one first`);
    }
    throw err;
  }

  return http.ok({
    goalId,
    title,
    description,
    status: 'active',
    order,
    createdAt: nowIso,
    updatedAt: nowIso,
    checkedInToday: false,
    todayNote: null,
    milestones,
    lastCheckInDate: null,
  });
};
