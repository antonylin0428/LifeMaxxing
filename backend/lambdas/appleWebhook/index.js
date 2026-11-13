'use strict';

// Apple App Store Server Notifications v2 webhook.
// Apple POSTs a signed JWS (JSON Web Signature) payload when a purchase event
// occurs. We cryptographically verify BOTH the outer notification envelope
// and the nested transaction info against Apple's root CA (SignedDataVerifier,
// from Apple's own app-store-server-library), then grant one community-
// creation credit. This is the async backup path to verifyApplePurchase -
// same consumable-credit model.

const fs = require('fs');
const path = require('path');
const { GetCommand, PutCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { SignedDataVerifier, Environment, VerificationException } = require('@apple/app-store-server-library');
const { dynamo, http } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

const COMMUNITY_PRODUCT_ID = 'com.lifemaxxing.app.community_creation_credit';
const BUNDLE_ID = process.env.APPLE_BUNDLE_ID || 'com.antonylin.lifemaxxing';
const APP_APPLE_ID = process.env.APPLE_APP_ID ? Number(process.env.APPLE_APP_ID) : undefined;
const ENVIRONMENT = process.env.APPLE_ENVIRONMENT === 'Sandbox' ? Environment.SANDBOX : Environment.PRODUCTION;
const NINETY_DAYS_S = 90 * 24 * 60 * 60;

const appleRootCA = fs.readFileSync(path.join(__dirname, 'AppleRootCA-G3.cer'));
const verifier = new SignedDataVerifier([appleRootCA], true, ENVIRONMENT, BUNDLE_ID, APP_APPLE_ID);

async function findUserByTransactionSub(transactionSub) {
  // The App Store Server Notifications payload contains the original appAccountToken
  // set during purchase (see iOS PurchaseService: we set .appAccountToken to the
  // user's Cognito sub UUID). Look up the user by that sub.
  const { Item } = await ddb.send(new GetCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${transactionSub}`, SK: 'PROFILE' },
  }));
  return Item || null;
}

async function deduplicateAndGrant(transactionId, userSub) {
  const pk = `TRANSACTION#${transactionId}`;
  const ttl = Math.floor(Date.now() / 1000) + NINETY_DAYS_S;

  // Atomic: write transaction record (fails if already exists) + update user.
  // We do two separate writes because DynamoDB TransactWrite across two tables
  // would require both table ARNs in IAM; simpler to use conditional PutItem first.
  try {
    await ddb.send(new PutCommand({
      TableName: TableNames.PURCHASE_EVENTS,
      Item: { PK: pk, userSub, transactionId, grantedAt: new Date().toISOString(), ttl },
      ConditionExpression: 'attribute_not_exists(PK)',
    }));
  } catch (err) {
    if (err.name === 'ConditionalCheckFailedException') {
      return { alreadyProcessed: true };
    }
    throw err;
  }

  await ddb.send(new UpdateCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    UpdateExpression: 'SET hasCommunityAccess = :t ADD communityCreateCredits :one',
    ExpressionAttributeValues: { ':t': true, ':one': 1 },
  }));

  return { alreadyProcessed: false };
}

exports.handler = async (event) => {
  let body;
  try {
    body = JSON.parse(event.body || '{}');
  } catch {
    return http.badRequest('Invalid JSON');
  }

  // Apple sends { signedPayload: '<JWS string>' }
  const { signedPayload } = body;
  if (!signedPayload || typeof signedPayload !== 'string') {
    return http.badRequest('signedPayload required');
  }

  let outerPayload;
  try {
    outerPayload = await verifier.verifyAndDecodeNotification(signedPayload);
  } catch (err) {
    if (err instanceof VerificationException) {
      console.warn(JSON.stringify({ msg: 'notification verification failed', status: err.status }));
      return { statusCode: 200, body: '{}' }; // return 200 to stop Apple retrying a payload that'll never verify
    }
    throw err;
  }

  const { notificationType, data } = outerPayload;

  // We only care about completed one-time purchases (this product is a
  // consumable, never a subscription, so there's no renewal event to handle).
  if (notificationType !== 'ONE_TIME_CHARGE') {
    return { statusCode: 200, body: JSON.stringify({ received: true }) };
  }

  if (!data?.signedTransactionInfo) {
    return http.badRequest('Missing signedTransactionInfo in notification data');
  }

  let txPayload;
  try {
    txPayload = await verifier.verifyAndDecodeTransaction(data.signedTransactionInfo);
  } catch (err) {
    if (err instanceof VerificationException) {
      console.warn(JSON.stringify({ msg: 'transaction verification failed', status: err.status }));
      return { statusCode: 200, body: '{}' };
    }
    throw err;
  }

  const { productId, transactionId, appAccountToken } = txPayload;

  if (productId !== COMMUNITY_PRODUCT_ID) {
    return { statusCode: 200, body: JSON.stringify({ received: true }) };
  }

  if (!appAccountToken) {
    console.error(JSON.stringify({ msg: 'no appAccountToken on transaction', transactionId }));
    return { statusCode: 200, body: '{}' };
  }

  const user = await findUserByTransactionSub(appAccountToken);
  if (!user) {
    console.error(JSON.stringify({ msg: 'user not found for appAccountToken', appAccountToken }));
    return { statusCode: 200, body: '{}' };
  }

  const { alreadyProcessed } = await deduplicateAndGrant(transactionId, appAccountToken);
  console.log(JSON.stringify({ msg: 'webhook processed', transactionId, appAccountToken, alreadyProcessed }));

  return { statusCode: 200, body: JSON.stringify({ received: true }) };
};
