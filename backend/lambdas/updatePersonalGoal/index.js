'use strict';

const { GetCommand, QueryCommand, UpdateCommand, PutCommand, TransactWriteCommand } = require('@aws-sdk/lib-dynamodb');
const {
  getUserSub,
  todayString,
  http,
  dynamo,
  normalizeTitle,
  validateTitle,
  normalizeOptionalText,
  validateOptionalText,
  validateAndNormalizeMilestones,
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

  if (body.milestones !== undefined) {
    const { error: milestonesError, milestones } = validateAndNormalizeMilestones(body.milestones);
    if (milestonesError) return http.badRequest(milestonesError);
    setExprs.push('milestones = :milestones');
    values[':milestones'] = milestones;
  }

  // The META counter item this goal's active/inactive transition touches,
  // if any - built below and appended to the same transaction as the goal
  // update itself, so the counter and the goal's actual status can never
  // drift apart even if the Lambda is interrupted mid-request.
  let counterTransactItem = null;

  if (body.status !== undefined) {
    if (!VALID_STATUSES.has(body.status)) return http.badRequest('status must be one of active, achieved, archived');

    const isActivating = body.status === 'active' && goal.status !== 'active';
    const isDeactivating = body.status !== 'active' && goal.status === 'active';

    if (isActivating || isDeactivating) {
      const { Items: existingGoals = [] } = await ddb.send(new QueryCommand({
        TableName: PERSONAL_GOALS_TABLE,
        KeyConditionExpression: 'PK = :pk AND begins_with(SK, :prefix)',
        ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': 'GOAL#' },
      }));
      // This goal's own (pre-change) status is still whatever it was before
      // this request in the snapshot above, so this count already
      // correctly reflects "active goals right now" either way - no need
      // to special-case including/excluding this goal itself.
      const currentActiveCount = existingGoals.filter((g) => g.status === 'active').length;

      if (isActivating && !canActivateAnotherGoal(currentActiveCount)) {
        return http.conflict(`You can have at most ${MAX_ACTIVE_GOALS} active goals - archive or complete one first`);
      }

      const metaKey = { PK: `USER#${userSub}`, SK: 'META' };
      // Lazily seed the active-goal counter from this request's own
      // authoritative Query above, the first time this runs for a user who
      // predates the counter - idempotent, see createPersonalGoal for the
      // other activation path sharing this same counter.
      try {
        await ddb.send(new PutCommand({
          TableName: PERSONAL_GOALS_TABLE,
          Item: { ...metaKey, activeGoalCount: currentActiveCount },
          ConditionExpression: 'attribute_not_exists(PK)',
        }));
      } catch (err) {
        if (err.name !== 'ConditionalCheckFailedException') throw err;
      }

      counterTransactItem = isActivating
        ? {
            // The real cap enforcement - atomic with the goal's status
            // write below, so two concurrent reactivations can never both
            // pass the way the plain currentActiveCount check above
            // (Query-then-compare) could.
            Update: {
              TableName: PERSONAL_GOALS_TABLE,
              Key: metaKey,
              UpdateExpression: 'ADD activeGoalCount :one',
              ConditionExpression: 'attribute_not_exists(activeGoalCount) OR activeGoalCount < :five',
              ExpressionAttributeValues: { ':one': 1, ':five': MAX_ACTIVE_GOALS },
            },
          }
        : {
            Update: {
              TableName: PERSONAL_GOALS_TABLE,
              Key: metaKey,
              UpdateExpression: 'ADD activeGoalCount :negOne',
              ExpressionAttributeValues: { ':negOne': -1 },
            },
          };
    }

    setExprs.push('#status = :status');
    values[':status'] = body.status;
    names['#status'] = 'status';
  }

  const goalUpdateParams = {
    TableName: PERSONAL_GOALS_TABLE,
    Key: key,
    UpdateExpression: `SET ${setExprs.join(', ')}`,
    ExpressionAttributeValues: values,
    ...(Object.keys(names).length > 0 ? { ExpressionAttributeNames: names } : {}),
  };

  let user;
  try {
    // When this request also writes the shared activeGoalCount counter,
    // the goal's own Update must be conditioned on the status this
    // request actually observed in the Get above - otherwise two
    // concurrent duplicate requests (double-tap, client retry) both
    // reading the same pre-change status would each add their own
    // +1/-1 to the counter for what is really a single transition,
    // drifting it out of sync with the true active-goal count.
    const transactGoalUpdate = counterTransactItem
      ? {
          Update: {
            ...goalUpdateParams,
            ConditionExpression: '#status = :prevStatus',
            ExpressionAttributeNames: names,
            ExpressionAttributeValues: { ...values, ':prevStatus': goal.status },
          },
        }
      : null;

    const [, userResult] = await Promise.all([
      counterTransactItem
        ? ddb.send(new TransactWriteCommand({
            TransactItems: [transactGoalUpdate, counterTransactItem],
          }))
        : ddb.send(new UpdateCommand(goalUpdateParams)),
      ddb.send(new GetCommand({ TableName: TableNames.USERS, Key: { PK: `USER#${userSub}`, SK: 'PROFILE' } })),
    ]);
    user = userResult.Item;
  } catch (err) {
    if (err.name === 'TransactionCanceledException') {
      return http.conflict(`You can have at most ${MAX_ACTIVE_GOALS} active goals - archive or complete one first`);
    }
    throw err;
  }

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
    milestones: values[':milestones'] ?? goal.milestones ?? [],
    lastCheckInDate: goal.lastCheckInDate ?? null,
    createdAt: goal.createdAt,
    updatedAt: values[':now'],
    checkedInToday: !!todayCheckIn,
    todayNote: todayCheckIn?.note ?? null,
  });
};
