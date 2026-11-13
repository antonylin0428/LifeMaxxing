'use strict';

// Joins a community via its short, shareable inviteCode instead of the raw
// communityId - same membership-creation logic as joinCommunity/index.js,
// just resolving the code to a communityId first via the lookup item
// (PK=INVITECODE#<code>) that createCommunity writes alongside the community.

const { GetCommand, PutCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  let body;
  try { body = JSON.parse(event.body || '{}'); } catch { return http.badRequest('Invalid JSON'); }

  const inviteCode = typeof body.inviteCode === 'string' ? body.inviteCode.trim().toUpperCase() : '';
  if (!inviteCode) return http.badRequest('inviteCode is required');

  const { Item: codeLookup } = await ddb.send(new GetCommand({
    TableName: TableNames.COMMUNITIES,
    Key: { PK: `INVITECODE#${inviteCode}`, SK: 'PROFILE' },
  }));
  if (!codeLookup) return http.notFound('Invalid invite code');

  const { communityId } = codeLookup;
  const { Item: community } = await ddb.send(new GetCommand({
    TableName: TableNames.COMMUNITIES,
    Key: { PK: `COMMUNITY#${communityId}`, SK: 'PROFILE' },
  }));
  if (!community) return http.notFound('Community not found');

  // Add membership (idempotent: if already a member return success)
  try {
    await ddb.send(new PutCommand({
      TableName: TableNames.COMMUNITIES,
      Item: {
        PK: `COMMUNITY#${communityId}`,
        SK: `MEMBER#${userSub}`,
        GSI1PK: `USER#${userSub}`,
        GSI1SK: `COMMUNITY#${communityId}`,
        userSub,
        communityId,
        communityXP: 0,
        joinedAt: new Date().toISOString(),
      },
      ConditionExpression: 'attribute_not_exists(PK) AND attribute_not_exists(SK)',
    }));
  } catch (err) {
    if (err.name === 'ConditionalCheckFailedException') {
      return http.ok({ joined: true, communityId, name: community.name });
    }
    throw err;
  }

  await ddb.send(new UpdateCommand({
    TableName: TableNames.COMMUNITIES,
    Key: { PK: `COMMUNITY#${communityId}`, SK: 'PROFILE' },
    UpdateExpression: 'ADD memberCount :one',
    ExpressionAttributeValues: { ':one': 1 },
  }));

  return http.ok({ joined: true, communityId, name: community.name });
};
