'use strict';

const { GetCommand, QueryCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const PERSONAL_GOALS_TABLE = TableNames.PERSONAL_GOALS;
const PAGE_SIZE = 30;
const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

// Paginated, note-bearing progress timeline for one goal - kept separate
// from getPersonalGoalHeatmap (which returns every check-in date, unpaginated,
// for calendar shading) since the two have very different size/shape needs.
exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const goalId = event.pathParameters?.goalId;
  if (!goalId) return http.badRequest('goalId path parameter required');

  const before = event.queryStringParameters?.before;
  if (before !== undefined && !DATE_PATTERN.test(before)) return http.badRequest('before must be YYYY-MM-DD');

  const { Item: goal } = await ddb.send(new GetCommand({
    TableName: PERSONAL_GOALS_TABLE,
    Key: { PK: `USER#${userSub}`, SK: `GOAL#${goalId}` },
  }));
  if (!goal) return http.notFound('Goal not found');

  const queryParams = before
    ? {
        TableName: PERSONAL_GOALS_TABLE,
        KeyConditionExpression: 'PK = :pk AND SK BETWEEN :lo AND :hi',
        ExpressionAttributeValues: {
          ':pk': `USER#${userSub}`,
          ':lo': `CHECKIN#${goalId}#`,
          ':hi': `CHECKIN#${goalId}#${before}`,
        },
        ScanIndexForward: false,
        // +2: one to absorb BETWEEN's inclusive upper bound re-matching the
        // exact boundary item the caller already has, one to detect whether
        // another page exists beyond this one.
        Limit: PAGE_SIZE + 2,
      }
    : {
        TableName: PERSONAL_GOALS_TABLE,
        KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
        ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': `CHECKIN#${goalId}#` },
        ScanIndexForward: false,
        Limit: PAGE_SIZE + 1,
      };

  const { Items: rawItems = [] } = await ddb.send(new QueryCommand(queryParams));
  const deduped = before && rawItems[0]?.date === before ? rawItems.slice(1) : rawItems;
  const hasMore = deduped.length > PAGE_SIZE;
  const checkIns = deduped.slice(0, PAGE_SIZE);

  return http.ok({
    goalId,
    checkIns: checkIns.map((c) => ({
      date: c.date,
      note: c.note ?? null,
      createdAt: c.createdAt,
      updatedAt: c.updatedAt,
    })),
    hasMore,
    nextBefore: hasMore ? checkIns[checkIns.length - 1].date : null,
  });
};
