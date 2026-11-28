'use strict';

const { GetCommand, QueryCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const {
  getUserSub,
  todayString,
  http,
  dynamo,
  normalizeTitle,
  validateTitle,
  normalizeOptionalText,
  validateOptionalText,
  MAX_DESCRIPTION_LENGTH,
  MAX_ACTIVE_GOALS,
  VALID_STATUSES,
  canActivateAnotherGoal,
} = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const PERSONAL_GOALS_TABLE = TableNames.PERSONAL_GOALS;

// One endpoint for edit + every status transition (active/achieved/archived,
// including re-activating an archived goal) rather than three separate
// action routes - same data, less lambda surface. The 5-active-goal cap is
// only ever re-checked when a PATCH would result in status becoming active.
exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const goalId = event.pathParameters?.goalId;
  if (!goalId) return http.badRequest('goalId path parameter required');

  let body;
  try { body = JSON.parse(event.body || '{}'); } catch { return http.badRequest('Request body must be valid JSON'); }

  const key = { PK: `USER#${userSub}`, SK: `GOAL#${goalId}` };
  const { Item: goal } = await ddb.send(new GetCommand({ TableName: PERSONAL_GOALS_TABLE, Key: key }));
  if (!goal) return http.notFound('Goal not found');

  const setExprs = ['updatedAt = :now'];
  const values = { ':now': new Date().toISOString() };
  const names = {};

  if (body.title !== undefined) {
    const title = normalizeTitle(body.title);
    const titleError = validateTitle(title);
    if (titleError) return http.badRequest(titleError);
    setExprs.push('title = :title');
    values[':title'] = title;
  }

  if (body.description !== undefined) {
    const description = normalizeOptionalText(body.description);
    const descriptionError = validateOptionalText(description, MAX_DESCRIPTION_LENGTH, 'description');
    if (descriptionError) return http.badRequest(descriptionError);
    setExprs.push('description = :description');
    values[':description'] = description;
  }

  if (body.status !== undefined) {
    if (!VALID_STATUSES.has(body.status)) return http.badRequest('status must be one of active, achieved, archived');
    if (body.status === 'active' && goal.status !== 'active') {
      const { Items: existingGoals = [] } = await ddb.send(new QueryCommand({
        TableName: PERSONAL_GOALS_TABLE,
        KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
        ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': 'GOAL#' },
      }));
      const activeCount = existingGoals.filter((g) => g.status === 'active' && g.goalId !== goalId).length;
      if (!canActivateAnotherGoal(activeCount)) {
        return http.conflict(`You can have at most ${MAX_ACTIVE_GOALS} active goals - archive or complete one first`);
      }
    }
    setExprs.push('#status = :status');
    values[':status'] = body.status;
    names['#status'] = 'status';
  }

  const [, { Item: user }] = await Promise.all([
    ddb.send(new UpdateCommand({
      TableName: PERSONAL_GOALS_TABLE,
      Key: key,
      UpdateExpression: `SET ${setExprs.join(', ')}`,
      ExpressionAttributeValues: values,
      ...(Object.keys(names).length > 0 ? { ExpressionAttributeNames: names } : {}),
    })),
    ddb.send(new GetCommand({ TableName: TableNames.USERS, Key: { PK: `USER#${userSub}`, SK: 'PROFILE' } })),
  ]);

  // Response mirrors listPersonalGoals' shape exactly (including today's
  // check-in state) so the iOS client can safely replace its whole local
  // copy of this goal with this response, not just the edited fields.
  const serverDate = todayString(user?.timezone);
  const { Item: todayCheckIn } = await ddb.send(new GetCommand({
    TableName: PERSONAL_GOALS_TABLE,
    Key: { PK: `USER#${userSub}`, SK: `CHECKIN#${goalId}#${serverDate}` },
  }));

  return http.ok({
    goalId,
    title: values[':title'] ?? goal.title,
    description: values[':description'] !== undefined ? values[':description'] : (goal.description ?? null),
    status: values[':status'] ?? goal.status,
    order: goal.order ?? 0,
    createdAt: goal.createdAt,
    updatedAt: values[':now'],
    checkedInToday: !!todayCheckIn,
    todayNote: todayCheckIn?.note ?? null,
  });
};
