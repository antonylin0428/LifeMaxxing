'use strict';

const { randomUUID } = require('crypto');
const { GetCommand, PutCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

const MAX_NAME_LENGTH = 60;
const MAX_DESCRIPTION_LENGTH = 280;
const INVITE_CODE_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O/1/I - easy to read aloud/type
const INVITE_CODE_LENGTH = 6;
const MAX_INVITE_CODE_ATTEMPTS = 5;

function generateInviteCode() {
  let code = '';
  for (let i = 0; i < INVITE_CODE_LENGTH; i++) {
    code += INVITE_CODE_CHARS[Math.floor(Math.random() * INVITE_CODE_CHARS.length)];
  }
  return code;
}

// Claims a unique invite code via a conditional put on a lookup item
// (PK=INVITECODE#<code>), retrying on the rare collision.
async function claimInviteCode(communityId) {
  for (let attempt = 0; attempt < MAX_INVITE_CODE_ATTEMPTS; attempt++) {
    const code = generateInviteCode();
    try {
      await ddb.send(new PutCommand({
        TableName: TableNames.COMMUNITIES,
        Item: { PK: `INVITECODE#${code}`, SK: 'PROFILE', communityId },
        ConditionExpression: 'attribute_not_exists(PK)',
      }));
      return code;
    } catch (err) {
      if (err.name !== 'ConditionalCheckFailedException') throw err;
      // Collision - try again with a freshly generated code.
    }
  }
  throw new Error('Could not claim a unique invite code after several attempts');
}

exports.handler = async (event) => {
  let userSub;
  try {
    userSub = getUserSub(event);
  } catch {
    return http.unauthorized('Missing or invalid identity claim');
  }

  const { Item: user } = await ddb.send(new GetCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
  }));
  if (!user) return http.notFound('User profile not found');

  let body;
  try {
    body = JSON.parse(event.body || '{}');
  } catch {
    return http.badRequest('Request body must be valid JSON');
  }

  const name = typeof body.name === 'string' ? body.name.trim() : '';
  if (!name || name.length > MAX_NAME_LENGTH) {
    return http.badRequest(`name is required (1-${MAX_NAME_LENGTH} characters)`);
  }
  const description = typeof body.description === 'string' ? body.description.trim() : '';
  if (description.length > MAX_DESCRIPTION_LENGTH) {
    return http.badRequest(`description must be ${MAX_DESCRIPTION_LENGTH} characters or fewer`);
  }

  // Atomic, conditional spend - the earlier read of user.communityCreateCredits
  // is NOT what gates this (two concurrent requests could both pass a plain
  // read-then-check). This conditional ADD is the real gate: it can only
  // succeed once per available credit, no matter how many requests race.
  try {
    await ddb.send(new UpdateCommand({
      TableName: TableNames.USERS,
      Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
      UpdateExpression: 'ADD communityCreateCredits :negone',
      ConditionExpression: 'communityCreateCredits > :zero',
      ExpressionAttributeValues: { ':negone': -1, ':zero': 0 },
    }));
  } catch (err) {
    if (err.name !== 'ConditionalCheckFailedException') throw err;
    return http.forbidden('Creating a community requires a community-creation credit');
  }

  const communityId = randomUUID();
  const inviteCode = await claimInviteCode(communityId);
  const nowIso = new Date().toISOString();
  const communityProfile = {
    PK: `COMMUNITY#${communityId}`,
    SK: 'PROFILE',
    communityId,
    name,
    description: description || null,
    createdBy: userSub,
    createdByUsername: user.username,
    createdAt: nowIso,
    memberCount: 1,
    inviteCode,
  };

  // Write community profile (conditional to prevent collision on UUID reuse)
  await ddb.send(new PutCommand({
    TableName: TableNames.COMMUNITIES,
    Item: communityProfile,
    ConditionExpression: 'attribute_not_exists(PK)',
  }));

  // Add creator as first member (GSI1 enables listMyCommunities queries)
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
      joinedAt: nowIso,
    },
  }));

  const { PK, SK, ...response } = communityProfile;
  return http.ok(response);
};
