'use strict';

const { GetCommand, TransactWriteCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const communityId = event.pathParameters?.communityId;
  if (!communityId) return http.badRequest('communityId path parameter required');

  const [{ Item: invite }, { Item: community }] = await Promise.all([
    ddb.send(new GetCommand({
      TableName: TableNames.COMMUNITIES,
      Key: { PK: `COMMUNITY#${communityId}`, SK: `INVITE#${userSub}` },
    })),
    ddb.send(new GetCommand({
      TableName: TableNames.COMMUNITIES,
      Key: { PK: `COMMUNITY#${communityId}`, SK: 'PROFILE' },
    })),
  ]);

  if (!invite) return http.notFound('No pending invite to this community');
  if (!community) return http.notFound('Community not found');

  // Mirrors friendAccept/index.js's shape: delete the invite + add
  // membership + bump memberCount, atomically.
  await ddb.send(new TransactWriteCommand({
    TransactItems: [
      {
        Delete: {
          TableName: TableNames.COMMUNITIES,
          Key: { PK: `COMMUNITY#${communityId}`, SK: `INVITE#${userSub}` },
        },
      },
      {
        Put: {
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
        },
      },
      {
        Update: {
          TableName: TableNames.COMMUNITIES,
          Key: { PK: `COMMUNITY#${communityId}`, SK: 'PROFILE' },
          UpdateExpression: 'ADD memberCount :one',
          ExpressionAttributeValues: { ':one': 1 },
        },
      },
    ],
  }));

  return http.ok({ communityId, name: community.name, status: 'ACCEPTED' });
};
