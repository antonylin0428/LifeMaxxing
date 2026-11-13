'use strict';

// Creator sends a direct invite to one of their existing in-app friends.
// Modeled on friendRequest/index.js's PK/SK/GSI1 shape, but scoped to
// CommunitiesTable instead of a new table: PK=COMMUNITY#<id>, SK=INVITE#<inviteeSub>,
// with GSI1PK=USER#<inviteeSub>, GSI1SK=INVITE#<communityId> for the
// "my pending invites" reverse lookup (listCommunityInvites). Distinguished
// from MEMBER# rows by both the base-table SK prefix and the GSI1SK prefix,
// so it can never collide with the membership-listing GSI1 query.

const { GetCommand, PutCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  const communityId = event.pathParameters?.communityId;
  if (!communityId) return http.badRequest('communityId path parameter required');

  let body;
  try { body = JSON.parse(event.body || '{}'); } catch { return http.badRequest('Invalid JSON'); }
  const { friendSub } = body;
  if (!friendSub || typeof friendSub !== 'string') return http.badRequest('friendSub is required');
  if (friendSub === userSub) return http.badRequest('Cannot invite yourself');

  const [{ Item: community }, { Item: friendship }, { Item: existingMembership }] = await Promise.all([
    ddb.send(new GetCommand({
      TableName: TableNames.COMMUNITIES,
      Key: { PK: `COMMUNITY#${communityId}`, SK: 'PROFILE' },
    })),
    ddb.send(new GetCommand({
      TableName: TableNames.FRIENDSHIPS,
      Key: { PK: `USER#${userSub}`, SK: `FRIEND#${friendSub}` },
    })),
    ddb.send(new GetCommand({
      TableName: TableNames.COMMUNITIES,
      Key: { PK: `COMMUNITY#${communityId}`, SK: `MEMBER#${friendSub}` },
    })),
  ]);

  if (!community) return http.notFound('Community not found');
  if (community.createdBy !== userSub) return http.forbidden('Only the community creator can send invites');
  if (!friendship) return http.badRequest('You can only invite people on your Friends list');
  if (existingMembership) return http.conflict('This person is already a member');

  try {
    await ddb.send(new PutCommand({
      TableName: TableNames.COMMUNITIES,
      Item: {
        PK: `COMMUNITY#${communityId}`,
        SK: `INVITE#${friendSub}`,
        GSI1PK: `USER#${friendSub}`,
        GSI1SK: `INVITE#${communityId}`,
        communityId,
        communityName: community.name,
        inviteeSub: friendSub,
        invitedBySub: userSub,
        invitedByUsername: community.createdByUsername,
        createdAt: new Date().toISOString(),
      },
      ConditionExpression: 'attribute_not_exists(PK)',
    }));
  } catch (err) {
    if (err.name === 'ConditionalCheckFailedException') {
      return http.conflict('An invite to this person is already pending');
    }
    throw err;
  }

  return http.ok({ friendSub, status: 'PENDING' });
};
