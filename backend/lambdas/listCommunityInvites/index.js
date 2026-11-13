'use strict';

const { QueryCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

exports.handler = async (event) => {
  let userSub;
  try { userSub = getUserSub(event); } catch { return http.unauthorized('Missing or invalid identity claim'); }

  // Pending invites addressed to me, via GSI1 (GSI1PK=USER#<mySub>,
  // GSI1SK=INVITE#<communityId>) - begins_with distinguishes these from
  // this same user's COMMUNITY# membership rows on the identical GSI1PK.
  const { Items } = await ddb.send(new QueryCommand({
    TableName: TableNames.COMMUNITIES,
    IndexName: 'GSI1',
    KeyConditionExpression: 'GSI1PK = :pk AND begins_with(GSI1SK, :prefix)',
    ExpressionAttributeValues: { ':pk': `USER#${userSub}`, ':prefix': 'INVITE#' },
  }));

  const invites = (Items || []).map(({ communityId, communityName, invitedByUsername, createdAt }) => ({
    communityId, communityName, invitedByUsername, createdAt,
  }));

  return http.ok({ invites });
};
