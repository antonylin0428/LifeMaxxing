'use strict';

// Private history of the caller's own gym photos - the Fitness check-in
// photo is still mandatory to log a workout (see completeTask/index.js and
// CategoryDetailView's fitnessSubmitCTA), but since the Friends Activity
// Feed stopped showing photos to anyone, this is now the ONLY place that
// photo is ever displayed again, and only to the person who took it. Never
// add a `sub`/userId parameter here - it must stay strictly self-scoped.

const { S3Client, GetObjectCommand } = require('@aws-sdk/client-s3');
const { getSignedUrl } = require('@aws-sdk/s3-request-presigner');
const { QueryCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, todayString, http, dynamo } = require('lifemaxxing-shared');

const s3 = new S3Client({});
const BUCKET = process.env.PHOTOS_BUCKET;
const { ddb, TableNames } = dynamo;

function daysAgo(n) {
  const d = new Date();
  d.setUTCDate(d.getUTCDate() - n);
  return d.toISOString().slice(0, 10);
}

exports.handler = async (event) => {
  let userSub;
  try {
    userSub = getUserSub(event);
  } catch {
    return http.unauthorized('Missing or invalid identity claim');
  }

  // Matches the bucket's own 7-day lifecycle rule (template.yaml) - nothing
  // querying past that window would ever find a live object anyway.
  const rangeStart = daysAgo(7);
  const today = todayString();

  const { Items = [] } = await ddb.send(new QueryCommand({
    TableName: TableNames.DAILY_LOGS,
    KeyConditionExpression: 'PK = :pk AND SK BETWEEN :start AND :end',
    FilterExpression: 'attribute_exists(photoS3Key)',
    ExpressionAttributeValues: {
      ':pk': `USER#${userSub}`,
      ':start': `LOG#${rangeStart}#FITNESS`,
      ':end': `LOG#${today}#FITNESS~`,
    },
  }));

  const photos = await Promise.all(Items.map(async (item) => {
    const command = new GetObjectCommand({ Bucket: BUCKET, Key: item.photoS3Key });
    const photoUrl = await getSignedUrl(s3, command, { expiresIn: 3600 });
    return { photoUrl, completedAt: item.completedAtServerTime, xpAwarded: item.xpAwarded };
  }));

  photos.sort((a, b) => b.completedAt.localeCompare(a.completedAt));

  return http.ok(photos);
};
