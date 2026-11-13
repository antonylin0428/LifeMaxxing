'use strict';

const { S3Client, GetObjectCommand } = require('@aws-sdk/client-s3');
const { getSignedUrl } = require('@aws-sdk/s3-request-presigner');
const { GetCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const s3 = new S3Client({});
const BUCKET = process.env.PHOTOS_BUCKET;

exports.handler = async (event) => {
  let userSub;
  try {
    userSub = getUserSub(event);
  } catch {
    return http.unauthorized('Missing or invalid identity claim');
  }

  let { Item } = await ddb.send(new GetCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
  }));

  if (!Item) return http.notFound('User profile not found');

  // One-time grandfather backfill: community access used to be an unlimited
  // boolean (hasCommunityAccess), now it's spent one creation credit at a
  // time. Buyers under the old model get exactly 1 free credit, granted
  // exactly once - the condition on communityCreateCreditsGrantedAt (not
  // just "credits missing") makes this race-safe against concurrent GetMe
  // calls instead of a plain ADD that could double-grant.
  if (Item.hasCommunityAccess === true && !Item.communityCreateCreditsGrantedAt) {
    try {
      const { Attributes } = await ddb.send(new UpdateCommand({
        TableName: TableNames.USERS,
        Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
        UpdateExpression: 'SET communityCreateCreditsGrantedAt = :now ADD communityCreateCredits :one',
        ConditionExpression: 'attribute_not_exists(communityCreateCreditsGrantedAt)',
        ExpressionAttributeValues: { ':now': new Date().toISOString(), ':one': 1 },
        ReturnValues: 'ALL_NEW',
      }));
      Item = Attributes;
    } catch (err) {
      if (err.name !== 'ConditionalCheckFailedException') throw err;
      // Another concurrent request already granted it - re-read to get the current value.
      const refetch = await ddb.send(new GetCommand({
        TableName: TableNames.USERS,
        Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
      }));
      Item = refetch.Item;
    }
  }

  const { PK, SK, achievements: rawAchievements, avatarKey, ...profile } = Item;

  let avatarUrl;
  if (avatarKey) {
    const cmd = new GetObjectCommand({ Bucket: BUCKET, Key: avatarKey });
    avatarUrl = await getSignedUrl(s3, cmd, { expiresIn: 3600 });
  }

  return http.ok({
    ...profile,
    achievements: rawAchievements ? [...rawAchievements] : [],
    hasCommunityAccess: profile.hasCommunityAccess ?? false,
    communityCreateCredits: profile.communityCreateCredits ?? 0,
    ...(avatarUrl !== undefined ? { avatarUrl } : {}),
  });
};
