'use strict';

const { GetCommand, QueryCommand, BatchGetCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, todayString, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const PERSONAL_GOALS_TABLE = TableNames.PERSONAL_GOALS;

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const [{ Items: goalItems = [] }, { Item: user }] = await Promise.all([
    ddb.send(new QueryCommand({
      TableName: PERSONAL_GOALS_TABLE,
      KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
      ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': 'GOAL#' },
    })),
    ddb.send(new GetCommand({
      TableName: TableNames.USERS,
      Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    })),
  ]);

  const serverDate = todayString(user?.timezone);
  const activeGoals = goalItems.filter((g) => g.status === 'active');

  const checkInMap = {};
  if (activeGoals.length > 0) {
    const { Responses } = await ddb.send(new BatchGetCommand({
      RequestItems: {
        [PERSONAL_GOALS_TABLE]: {
          Keys: activeGoals.map((g) => ({ PK: `USER#${userSub}`, SK: `CHECKIN#${g.goalId}#${serverDate}` })),
        },
      },
    }));
    for (const item of (Responses?.[PERSONAL_GOALS_TABLE] || [])) {
      checkInMap[item.goalId] = item;
    }
  }

  const goals = goalItems
    .sort((a, b) => (a.order ?? 0) - (b.order ?? 0))
    .map((g) => ({
      goalId: g.goalId,
      title: g.title,
      description: g.description ?? null,
      status: g.status,
      order: g.order ?? 0,
      milestones: g.milestones ?? [],
      lastCheckInDate: g.lastCheckInDate ?? null,
      createdAt: g.createdAt,
      updatedAt: g.updatedAt,
      checkedInToday: !!checkInMap[g.goalId],
      todayNote: checkInMap[g.goalId]?.note ?? null,
    }));

  return http.ok({ goals });
};
