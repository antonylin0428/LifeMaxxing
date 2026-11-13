'use strict';

const { GetCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

const MAX_NAME_LENGTH = 60;
const MAX_DESCRIPTION_LENGTH = 280;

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
  if (community.createdBy !== userSub) return http.forbidden('Only the community creator can edit this community');

  let body;
  try { body = JSON.parse(event.body || '{}'); } catch { return http.badRequest('Invalid JSON'); }

  const name = typeof body.name === 'string' ? body.name.trim() : '';
  if (!name || name.length > MAX_NAME_LENGTH) {
    return http.badRequest(`name is required (1-${MAX_NAME_LENGTH} characters)`);
  }
  const description = typeof body.description === 'string' ? body.description.trim() : '';
  if (description.length > MAX_DESCRIPTION_LENGTH) {
    return http.badRequest(`description must be ${MAX_DESCRIPTION_LENGTH} characters or fewer`);
  }

  await ddb.send(new UpdateCommand({
    TableName: TableNames.COMMUNITIES,
    Key: { PK: `COMMUNITY#${communityId}`, SK: 'PROFILE' },
    UpdateExpression: 'SET #name = :name, description = :description',
    ExpressionAttributeNames: { '#name': 'name' },
    ExpressionAttributeValues: { ':name': name, ':description': description || null },
  }));

  return http.ok({ communityId, name, description: description || null });
};
