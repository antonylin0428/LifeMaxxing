'use strict';

const { QueryCommand, PutCommand } = require('@aws-sdk/lib-dynamodb');
const { randomUUID } = require('node:crypto');
const {
  getUserSub,
  http,
  dynamo,
  normalizeTitle,
  validateTitle,
  normalizeOptionalText,
  validateOptionalText,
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

  await ddb.send(new PutCommand({
    TableName: PERSONAL_GOALS_TABLE,
    Item: {
      PK: `USER#${userSub}`,
      SK: `GOAL#${goalId}`,
      goalId,
      title,
      description,
      status: 'active',
      order,
      createdAt: nowIso,
      updatedAt: nowIso,
    },
  }));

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
  });
};
