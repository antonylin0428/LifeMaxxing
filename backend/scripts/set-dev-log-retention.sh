#!/usr/bin/env bash
# Sets 14-day CloudWatch Logs retention on every log group belonging to
# lifemaxxing-backend-dev. Deliberately a script, not a template-managed
# AWS::Logs::LogGroup resource per function - that would add ~50 boilerplate
# resources (or an Fn::ForEach block) to template.yaml for a cost difference
# of pennies/year at this app's scale. put-retention-policy is idempotent,
# so re-running this is always safe.
#
# Re-run after deploying any NEW Lambda function to dev - a fresh function's
# log group is created on first invocation with "Never expire" until this
# has been run against it at least once.
set -euo pipefail

REGION="us-east-1"
PREFIX="/aws/lambda/lifemaxxing-backend-dev-"
RETENTION_DAYS=14

log_groups=$(aws logs describe-log-groups \
  --region "$REGION" \
  --log-group-name-prefix "$PREFIX" \
  --query "logGroups[].logGroupName" \
  --output text)

if [[ -z "$log_groups" ]]; then
  echo "No log groups found with prefix $PREFIX - is the dev stack deployed?" >&2
  exit 1
fi

count=0
for log_group in $log_groups; do
  aws logs put-retention-policy \
    --region "$REGION" \
    --log-group-name "$log_group" \
    --retention-in-days "$RETENTION_DAYS"
  count=$((count + 1))
done

echo "Set ${RETENTION_DAYS}-day retention on $count log group(s)."
