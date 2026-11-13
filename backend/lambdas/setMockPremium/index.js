'use strict';

// TESTING-ONLY: lets a signed-in user grant themselves a mock
// community-creation credit with no payment behind it. This stands in for
// the real entitlement source (verifyApplePurchase/appleWebhook) - when
// real payments are live, DISABLE THIS by removing the ENVIRONMENT=dev
// variable from this function (see template.yaml), or delete the route
// entirely. As long as that variable is set, any signed-in user can call
// this to bypass the paywall - it is a standing backdoor until removed.

const { UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

exports.handler = async (event) => {
  if (process.env.ENVIRONMENT !== 'dev') return http.notFound('Not found');

  let userSub;
  try {
    userSub = getUserSub(event);
  } catch {
    return http.unauthorized('Missing or invalid identity claim');
  }

  let body;
  try {
    body = JSON.parse(event.body || '{}');
  } catch {
    return http.badRequest('Request body must be valid JSON');
  }
  if (typeof body.hasCommunityAccess !== 'boolean') {
    return http.badRequest('hasCommunityAccess (boolean) is required');
  }

  const { Attributes } = await ddb.send(new UpdateCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    // Each "true" tap grants one more mock credit - lets testing create
    // more than one community without calling this repeatedly via curl.
    UpdateExpression: body.hasCommunityAccess
      ? 'SET hasCommunityAccess = :v ADD communityCreateCredits :one'
      : 'SET hasCommunityAccess = :v',
    ExpressionAttributeValues: body.hasCommunityAccess
      ? { ':v': true, ':one': 1 }
      : { ':v': false },
    ReturnValues: 'UPDATED_NEW',
  }));

  return http.ok({
    hasCommunityAccess: body.hasCommunityAccess,
    communityCreateCredits: Attributes?.communityCreateCredits ?? 0,
  });
};
