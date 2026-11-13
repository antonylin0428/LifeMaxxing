'use strict';

const { GetCommand, QueryCommand, PutCommand, DeleteCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

const VALID_TRACKING_TYPES = new Set(['photo', 'text', 'both', 'numeric']);
const VALID_DIRECTIONS = new Set(['at_least', 'at_most']);
const MAX_TARGET_VALUE = 100000;
const MAX_UNIT_LENGTH = 20;
const DEFAULT_XP_VALUE = 10;
const MIN_XP_VALUE = 1;
const MAX_XP_VALUE = 500;

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const communityId = event.pathParameters?.communityId;
  if (!communityId) return http.badRequest('communityId path parameter required');

  const { Item: community } = await ddb.send(new GetCommand({
    TableName: TableNames.COMMUNITIES,
    Key: { PK: `COMMUNITY#${communityId}`, SK: 'PROFILE' },
  }));
  if (!community) return http.notFound('Community not found');
  if (community.createdBy !== userSub) return http.forbidden('Only the community creator can manage goals');

  let body;
  try { body = JSON.parse(event.body || '{}'); } catch { return http.badRequest('Invalid JSON'); }

  const { goals } = body;
  if (!Array.isArray(goals)) return http.badRequest('goals must be an array');
  if (goals.length > 20) return http.badRequest('Maximum 20 goals per community');

  for (const g of goals) {
    if (!g.goalId || typeof g.goalId !== 'string') return http.badRequest('Each goal must have a goalId string');
    if (!g.name || typeof g.name !== 'string' || g.name.trim().length === 0) return http.badRequest('Each goal must have a non-empty name');
    if (g.name.length > 60) return http.badRequest('Goal name must be 60 characters or fewer');
    if (!VALID_TRACKING_TYPES.has(g.trackingType)) return http.badRequest('trackingType must be photo, text, both, or numeric');
    if (g.xpValue !== undefined) {
      if (!Number.isInteger(g.xpValue) || g.xpValue < MIN_XP_VALUE || g.xpValue > MAX_XP_VALUE) {
        return http.badRequest(`xpValue must be a whole number between ${MIN_XP_VALUE} and ${MAX_XP_VALUE}`);
      }
    }
    if (g.trackingType === 'numeric') {
      if (typeof g.targetValue !== 'number' || !Number.isFinite(g.targetValue) || g.targetValue <= 0 || g.targetValue > MAX_TARGET_VALUE) {
        return http.badRequest(`targetValue must be a positive number up to ${MAX_TARGET_VALUE}`);
      }
      if (!g.unit || typeof g.unit !== 'string' || g.unit.trim().length === 0 || g.unit.length > MAX_UNIT_LENGTH) {
        return http.badRequest(`unit is required (1-${MAX_UNIT_LENGTH} characters) for numeric goals`);
      }
      if (g.direction !== undefined && !VALID_DIRECTIONS.has(g.direction)) {
        return http.badRequest('direction must be at_least or at_most');
      }
    }
  }

  // Fetch existing goals to find which ones to delete
  const existingRes = await ddb.send(new QueryCommand({
    TableName: TableNames.COMMUNITIES,
    KeyConditionExpression: 'PK = :pk AND SK BETWEEN :start AND :end',
    ExpressionAttributeValues: {
      ':pk': `COMMUNITY#${communityId}`,
      ':start': 'GOAL#',
      ':end': 'GOAL#~',
    },
    ProjectionExpression: 'goalId',
  }));

  const newGoalIds = new Set(goals.map(g => g.goalId));
  const toDelete = (existingRes.Items || []).filter(g => !newGoalIds.has(g.goalId));
  const now = new Date().toISOString();

  await Promise.all([
    ...toDelete.map(g =>
      ddb.send(new DeleteCommand({
        TableName: TableNames.COMMUNITIES,
        Key: { PK: `COMMUNITY#${communityId}`, SK: `GOAL#${g.goalId}` },
      }))
    ),
    ...goals.map((g, idx) =>
      ddb.send(new PutCommand({
        TableName: TableNames.COMMUNITIES,
        Item: {
          PK: `COMMUNITY#${communityId}`,
          SK: `GOAL#${g.goalId}`,
          communityId,
          goalId: g.goalId,
          name: g.name.trim(),
          description: g.description?.trim() || null,
          icon: g.icon || 'star.fill',
          trackingType: g.trackingType,
          order: g.order ?? idx,
          xpValue: g.xpValue ?? DEFAULT_XP_VALUE,
          isActive: true,
          updatedAt: now,
          ...(g.trackingType === 'numeric' ? {
            targetValue: g.targetValue,
            unit: g.unit.trim(),
            direction: g.direction ?? 'at_least',
          } : {}),
        },
      }))
    ),
  ]);

  return http.ok({ goals: goals.map((g, idx) => ({ ...g, order: g.order ?? idx, xpValue: g.xpValue ?? DEFAULT_XP_VALUE })) });
};
