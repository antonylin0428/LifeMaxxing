'use strict';

// Called by iOS immediately after a successful StoreKit 2 purchase.
// The iOS app passes the signed JWS transaction string from StoreKit.
// We cryptographically verify it against Apple's root CA (SignedDataVerifier,
// from Apple's own app-store-server-library - NOT just decoding the payload
// and trusting it, which is spoofable) then grant one community-creation
// credit. This is a CONSUMABLE purchase: a user can buy multiple credits,
// one community per credit.
//
// This is the primary grant path (synchronous, user is waiting). The Apple
// webhook (appleWebhook Lambda) is the async backup for edge cases (app
// crash, network failure after purchase).

const fs = require('fs');
const path = require('path');
const { GetCommand, PutCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { SignedDataVerifier, Environment, VerificationException } = require('@apple/app-store-server-library');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;

const COMMUNITY_PRODUCT_ID = 'com.lifemaxxing.app.community_creation_credit';
const NINETY_DAYS_S = 90 * 24 * 60 * 60;

const BUNDLE_ID = process.env.APPLE_BUNDLE_ID || 'com.antonylin.lifemaxxing';
const APP_APPLE_ID = process.env.APPLE_APP_ID ? Number(process.env.APPLE_APP_ID) : undefined;
const ENVIRONMENT = process.env.APPLE_ENVIRONMENT === 'Sandbox' ? Environment.SANDBOX : Environment.PRODUCTION;

const appleRootCA = fs.readFileSync(path.join(__dirname, 'AppleRootCA-G3.cer'));
const verifier = new SignedDataVerifier([appleRootCA], true, ENVIRONMENT, BUNDLE_ID, APP_APPLE_ID);

exports.handler = async (event) => {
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

  const { signedTransactionInfo } = body;
  if (!signedTransactionInfo || typeof signedTransactionInfo !== 'string') {
    return http.badRequest('signedTransactionInfo (string) is required');
  }

  let txPayload;
  try {
    txPayload = await verifier.verifyAndDecodeTransaction(signedTransactionInfo);
  } catch (err) {
    if (err instanceof VerificationException) {
      console.warn(JSON.stringify({ msg: 'transaction verification failed', status: err.status }));
      return http.badRequest('Could not verify purchase with Apple');
    }
    throw err;
  }

  const { productId, transactionId } = txPayload;

  if (productId !== COMMUNITY_PRODUCT_ID) {
    return http.badRequest('Unexpected productId: ' + productId);
  }
  if (!transactionId) {
    return http.badRequest('Transaction ID missing from signed payload');
  }

  // Ensure the user exists
  const { Item: user } = await ddb.send(new GetCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
  }));
  if (!user) return http.notFound('User profile not found');

  // Deduplicate: if this transactionId was already processed, still return success
  const pk = `TRANSACTION#${transactionId}`;
  const ttl = Math.floor(Date.now() / 1000) + NINETY_DAYS_S;

  try {
    await ddb.send(new PutCommand({
      TableName: TableNames.PURCHASE_EVENTS,
      Item: { PK: pk, userSub, transactionId, grantedAt: new Date().toISOString(), ttl },
      ConditionExpression: 'attribute_not_exists(PK)',
    }));
  } catch (err) {
    if (err.name !== 'ConditionalCheckFailedException') throw err;
    // Already processed — still return success so the app can proceed
    const { Item: current } = await ddb.send(new GetCommand({
      TableName: TableNames.USERS,
      Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    }));
    return http.ok({ communityCreateCredits: current?.communityCreateCredits ?? 0 });
  }

  const { Attributes } = await ddb.send(new UpdateCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    UpdateExpression: 'SET hasCommunityAccess = :t ADD communityCreateCredits :one',
    ExpressionAttributeValues: { ':t': true, ':one': 1 },
    ReturnValues: 'UPDATED_NEW',
  }));

  console.log(JSON.stringify({ msg: 'purchase verified', userSub, transactionId, productId }));
  return http.ok({ communityCreateCredits: Attributes?.communityCreateCredits ?? 1 });
};
