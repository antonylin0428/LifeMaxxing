'use strict';

const { GetCommand, QueryCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const PERSONAL_GOALS_TABLE = TableNames.PERSONAL_GOALS;
const DEFAULT_LIMIT = 90;

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const goalId = event.pathParameters?.goalId;
  if (!goalId) return http.badRequest('goalId path parameter required');

  const { Item: goal } = await ddb.send(new GetCommand({
    TableName: PERSONAL_GOALS_TABLE,
    Key: { PK: `USER#${userSub}`, SK: `GOAL#${goalId}` },
  }));
  if (!goal) return http.notFound('Goal not found');

  const { Items: checkIns = [] } = await ddb.send(new QueryCommand({
    TableName: PERSONAL_GOALS_TABLE,
    KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
    ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': `CHECKIN#${goalId}#` },
    ScanIndexForward: false, // newest first
    Limit: DEFAULT_LIMIT,
  }));

  return http.ok({
    goalId,
    checkIns: checkIns.map((c) => ({
      date: c.date,
      note: c.note ?? null,
      createdAt: c.createdAt,
      updatedAt: c.updatedAt,
    })),
  });
};
