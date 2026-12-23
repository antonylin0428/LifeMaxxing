'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');

// Regression test for a real production bug found via live integration
// testing (not caught by any pure-logic unit test): CreatePersonalGoalFunction's
// TransactWriteCommand includes an Update on PersonalGoalsTable (the
// activeGoalCount counter), but its IAM policy only granted
// dynamodb:Query/PutItem/TransactWriteItems - missing UpdateItem - so every
// real "create goal" request failed with AccessDeniedException in both
// dev and prod until this was caught and fixed.
//
// This statically cross-checks, for each Personal Goals lambda, that every
// DynamoDB command verb used in its code (`new XCommand(...)`) has a
// matching `dynamodb:XItem` action granted somewhere in its template.yaml
// policy block. Deliberately coarse (it doesn't verify the action is
// attached to the *right* resource ARN, just that it exists at all in the
// function's policy) - that's enough to catch "entirely missing action"
// bugs like this one without needing a YAML parser dependency this
// project doesn't otherwise have.

const BACKEND_ROOT = path.join(__dirname, '..', '..');
const TEMPLATE_PATH = path.join(BACKEND_ROOT, 'template.yaml');
const templateSource = fs.readFileSync(TEMPLATE_PATH, 'utf8');

const COMMAND_TO_ACTION = {
  Get: 'dynamodb:GetItem',
  Put: 'dynamodb:PutItem',
  Update: 'dynamodb:UpdateItem',
  Delete: 'dynamodb:DeleteItem',
  Query: 'dynamodb:Query',
  Scan: 'dynamodb:Scan',
  BatchGet: 'dynamodb:BatchGetItem',
  BatchWrite: 'dynamodb:BatchWriteItem',
  TransactWrite: 'dynamodb:TransactWriteItems',
};

const PERSONAL_GOALS_LAMBDAS = [
  { logicalId: 'CreatePersonalGoalFunction', dir: 'createPersonalGoal' },
  { logicalId: 'UpdatePersonalGoalFunction', dir: 'updatePersonalGoal' },
  { logicalId: 'CheckInPersonalGoalFunction', dir: 'checkInPersonalGoal' },
  { logicalId: 'UndoPersonalGoalCheckInFunction', dir: 'undoPersonalGoalCheckIn' },
  { logicalId: 'ListPersonalGoalsFunction', dir: 'listPersonalGoals' },
  { logicalId: 'GetPersonalGoalHistoryFunction', dir: 'getPersonalGoalHistory' },
  { logicalId: 'GetPersonalGoalHeatmapFunction', dir: 'getPersonalGoalHeatmap' },
];

function extractFunctionBlock(logicalId) {
  // Every top-level resource in this template is declared at exactly
  // 2-space indent ("  SomeFunction:") - the next such line marks the end
  // of the current resource's block.
  const startMatch = templateSource.match(new RegExp(`^  ${logicalId}:\\n`, 'm'));
  assert.ok(startMatch, `template.yaml has no "${logicalId}:" resource`);
  const start = startMatch.index + startMatch[0].length;
  const rest = templateSource.slice(start);
  const nextResourceMatch = rest.match(/^  [A-Za-z0-9]+:\n/m);
  return nextResourceMatch ? rest.slice(0, nextResourceMatch.index) : rest;
}

function grantedActions(functionBlock) {
  return new Set(functionBlock.match(/dynamodb:\w+/g) || []);
}

function usedCommandVerbs(lambdaDir) {
  const source = fs.readFileSync(path.join(BACKEND_ROOT, 'lambdas', lambdaDir, 'index.js'), 'utf8');
  const verbs = new Set();
  for (const [verb] of Object.entries(COMMAND_TO_ACTION)) {
    if (new RegExp(`new ${verb}Command\\b`).test(source)) verbs.add(verb);
  }
  return verbs;
}

for (const { logicalId, dir } of PERSONAL_GOALS_LAMBDAS) {
  test(`${logicalId}'s IAM policy grants every DynamoDB action its code actually calls`, () => {
    const block = extractFunctionBlock(logicalId);
    const granted = grantedActions(block);
    const used = usedCommandVerbs(dir);

    for (const verb of used) {
      const requiredAction = COMMAND_TO_ACTION[verb];
      assert.ok(
        granted.has(requiredAction),
        `${logicalId} uses new ${verb}Command(...) in lambdas/${dir}/index.js but its template.yaml `
          + `policy never grants ${requiredAction} - this is exactly the class of bug that made `
          + `CreatePersonalGoalFunction's "create goal" endpoint fail with AccessDeniedException in `
          + `both dev and prod.`
      );
    }
  });
}
