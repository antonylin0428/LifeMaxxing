'use strict';

const { GetCommand, QueryCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, todayString, daysBetween, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const PERSONAL_GOALS_TABLE = TableNames.PERSONAL_GOALS;

// Every check-in date for one goal, unpaginated - this is a 5-goal personal
// feature with at most one check-in per goal per day, so even a multi-year
// user's full history is at most a few hundred short date strings. Drives
// the calendar heatmap (shading) and the goal-specific stat tiles, kept
// separate from getPersonalGoalHistory's paginated, note-bearing timeline.
exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const goalId = event.pathParameters?.goalId;
  if (!goalId) return http.badRequest('goalId path parameter required');

  const [{ Item: goal }, { Item: user }] = await Promise.all([
    ddb.send(new GetCommand({ TableName: PERSONAL_GOALS_TABLE, Key: { PK: `USER#${userSub}`, SK: `GOAL#${goalId}` } })),
    ddb.send(new GetCommand({ TableName: TableNames.USERS, Key: { PK: `USER#${userSub}`, SK: 'PROFILE' } })),
  ]);
  if (!goal) return http.notFound('Goal not found');

  const { Items: checkIns = [] } = await ddb.send(new QueryCommand({
    TableName: PERSONAL_GOALS_TABLE,
    KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
    ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': `CHECKIN#${goalId}#` },
  }));

  const dates = checkIns.map((c) => c.date).sort();
  const serverDate = todayString(user?.timezone);
  const currentMonthPrefix = serverDate.slice(0, 7);

  let progressDaysThisWeek = 0;
  let progressDaysThisMonth = 0;
  for (const date of dates) {
    const age = daysBetween(date, serverDate);
    if (age >= 0 && age < 7) progressDaysThisWeek += 1;
    if (date.slice(0, 7) === currentMonthPrefix) progressDaysThisMonth += 1;
  }

  return http.ok({
    goalId,
    dates,
    totalProgressDays: dates.length,
    progressDaysThisWeek,
    progressDaysThisMonth,
    lastProgressDate: dates.length > 0 ? dates[dates.length - 1] : null,
  });
};
