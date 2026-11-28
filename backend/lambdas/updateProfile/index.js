'use strict';

const { QueryCommand, UpdateCommand } = require('@aws-sdk/lib-dynamodb');
const { getUserSub, http, dynamo, isValidTimezone, isValidCategory } = require('lifemaxxing-shared');

const { ddb, TableNames } = dynamo;
const USERNAME_RE = /^[a-zA-Z0-9_]{3,20}$/;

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
    return http.badRequest('Invalid JSON');
  }

  const { username, avatarKey, timezone, primaryFocus, onboardingComplete, shareActivityWithFriends } = body;
  if (username === undefined && avatarKey === undefined && timezone === undefined
      && primaryFocus === undefined && onboardingComplete === undefined && shareActivityWithFriends === undefined) {
    return http.badRequest(
      'Provide at least one of: username, avatarKey, timezone, primaryFocus, onboardingComplete, shareActivityWithFriends'
    );
  }

  const nowIso = new Date().toISOString();
  const setExprs = ['#ua = :ua'];
  const removeExprs = [];
  const names = { '#ua': 'updatedAt' };
  const vals = { ':ua': nowIso };

  if (username !== undefined) {
    if (!USERNAME_RE.test(username)) {
      return http.badRequest('Username must be 3–20 characters: letters, numbers, underscores only');
    }
    const { Items } = await ddb.send(new QueryCommand({
      TableName: TableNames.USERS,
      IndexName: 'GSI1',
      KeyConditionExpression: 'GSI1PK = :gsi1pk',
      ExpressionAttributeValues: { ':gsi1pk': `USERNAME#${username}` },
    }));
    const owner = (Items || [])[0];
    if (owner && owner.PK !== `USER#${userSub}`) {
      return http.conflict('Username is already taken');
    }
    setExprs.push('#un = :un', 'GSI1PK = :gsi1pk', 'GSI1SK = :gsi1sk');
    names['#un'] = 'username';
    vals[':un'] = username;
    vals[':gsi1pk'] = `USERNAME#${username}`;
    vals[':gsi1sk'] = 'PROFILE';
  }

  if (avatarKey !== undefined) {
    setExprs.push('avatarKey = :avatarKey');
    vals[':avatarKey'] = avatarKey;
  }

  if (timezone !== undefined) {
    if (!isValidTimezone(timezone)) {
      return http.badRequest('timezone must be a valid IANA timezone identifier');
    }
    setExprs.push('#tz = :tz');
    names['#tz'] = 'timezone';
    vals[':tz'] = timezone;
  }

  // Onboarding "starting focus" preference. Purely a personalization hint for
  // which category to surface first - it does NOT enable/disable categories
  // (that stays with PUT /me/categories/{id}) and touches no XP/streak/rank
  // field. null clears it, which is also the legacy state for accounts that
  // onboarded before this field existed.
  if (primaryFocus !== undefined) {
    if (primaryFocus === null) {
      removeExprs.push('primaryFocus');
    } else if (typeof primaryFocus !== 'string' || !isValidCategory(primaryFocus)) {
      return http.badRequest('primaryFocus must be a known categoryId, or null to clear it');
    } else {
      setExprs.push('primaryFocus = :pf');
      vals[':pf'] = primaryFocus;
    }
  }

  // Controls whether the Friends Activity Feed shows this person's
  // completions to their friends. Absence of the attribute means "sharing"
  // (see getFriendsFeed) - only an explicit false here ever writes it, so
  // flipping it back on just removes the attribute rather than writing
  // true, keeping "unset" and "true" equivalent on read.
  if (shareActivityWithFriends !== undefined) {
    if (typeof shareActivityWithFriends !== 'boolean') {
      return http.badRequest('shareActivityWithFriends must be a boolean');
    }
    if (shareActivityWithFriends === false) {
      setExprs.push('shareActivityWithFriends = :saf');
      vals[':saf'] = false;
    } else {
      removeExprs.push('shareActivityWithFriends');
    }
  }

  // Server-authoritative "this account finished setup" marker. The client
  // sends a boolean intent only - the timestamp is stamped here, and
  // if_not_exists keeps the original completion time if it's sent twice.
  if (onboardingComplete !== undefined) {
    if (onboardingComplete !== true) {
      return http.badRequest('onboardingComplete may only be set to true');
    }
    setExprs.push('onboardingCompletedAt = if_not_exists(onboardingCompletedAt, :now)');
    vals[':now'] = nowIso;
  }

  const updateExpression = removeExprs.length > 0
    ? `SET ${setExprs.join(', ')} REMOVE ${removeExprs.join(', ')}`
    : `SET ${setExprs.join(', ')}`;

  await ddb.send(new UpdateCommand({
    TableName: TableNames.USERS,
    Key: { PK: `USER#${userSub}`, SK: 'PROFILE' },
    UpdateExpression: updateExpression,
    ExpressionAttributeNames: names,
    ExpressionAttributeValues: vals,
  }));

  return http.ok({ updated: true });
};
