#!/usr/bin/env bash
# Like apple-signin-preview.sh, but touches NOTHING except the 4 Apple
# Sign-In parameter values. Instead of a fresh `sam build`/`sam package`
# (which re-submits every Lambda's current working-tree code - including
# whatever unrelated, not-yet-deployed edits happen to be sitting in the
# repo at the time), this fetches the EXACT template CloudFormation already
# has live (`get-template --template-stage Original`) and resubmits it
# byte-for-byte, changing only parameter values.
#
# AppleIdentityProvider (Condition: HasAppleSignIn) is already declared in
# the live template from the last deploy - it just evaluates to "skip"
# because AppleSignInServicesId is still blank. Flipping that one parameter
# to a real value is the only thing that can change in the resulting
# change set: the new AppleIdentityProvider resource, and the
# CognitoUserPoolClient's SupportedIdentityProviders list picking it up.
# No Lambda code, no layer version, no other resource is touched, because
# the template body itself doesn't change at all - only parameter values do.
#
# Do NOT run this with `bash -x` or `set -x`.
#
# Usage: backend/scripts/apple-signin-preview-isolated.sh

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."  # -> backend/

ENV_FILE=".env.apple"
STACK_NAME="lifemaxxing-backend"
REGION="us-east-1"
S3_BUCKET="aws-sam-cli-managed-default-samclisourcebucket-dqjaj8l1mus8"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing backend/$ENV_FILE." >&2
  echo "Copy backend/.env.apple.example to backend/$ENV_FILE and fill in your real values first." >&2
  exit 1
fi

chmod 600 "$ENV_FILE"

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

for var in APPLE_SIGNIN_SERVICES_ID APPLE_SIGNIN_TEAM_ID APPLE_SIGNIN_KEY_ID APPLE_SIGNIN_PRIVATE_KEY; do
  if [[ -z "${!var:-}" ]]; then
    echo "Missing required value: $var (check backend/$ENV_FILE)" >&2
    exit 1
  fi
done

case "$APPLE_SIGNIN_PRIVATE_KEY" in
  *"BEGIN PRIVATE KEY"*"END PRIVATE KEY"*) ;;
  *)
    echo "APPLE_SIGNIN_PRIVATE_KEY doesn't look like a PEM private key (missing BEGIN/END markers)." >&2
    exit 1
    ;;
esac

LIVE_TEMPLATE="$(mktemp "${TMPDIR:-/tmp}/lifemaxxing-live-template.XXXXXX")"
PARAMS_FILE="$(mktemp "${TMPDIR:-/tmp}/lifemaxxing-params.XXXXXX")"
chmod 600 "$PARAMS_FILE"
trap 'rm -f "$LIVE_TEMPLATE" "$PARAMS_FILE"' EXIT

echo "Fetching the exact template currently deployed (no local edits included)..." >&2
aws cloudformation get-template --stack-name "$STACK_NAME" --template-stage Original --region "$REGION" --query 'TemplateBody' --output text > "$LIVE_TEMPLATE"

TEMPLATE_KEY="lifemaxxing-backend/apple-signin-isolated-$(date +%s).yaml"
aws s3 cp "$LIVE_TEMPLATE" "s3://$S3_BUCKET/$TEMPLATE_KEY" --region "$REGION" >/dev/null
TEMPLATE_URL="https://${S3_BUCKET}.s3.${REGION}.amazonaws.com/${TEMPLATE_KEY}"

echo "Preparing parameters (secrets are read from the environment, never from argv)..." >&2
CURRENT_PARAMS_JSON="$(aws cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$REGION" --query 'Stacks[0].Parameters' --output json)"

jq -n \
  --argjson current "$CURRENT_PARAMS_JSON" \
  '
  $current
  | map(
      if .ParameterKey == "AppleSignInServicesId" then {ParameterKey: .ParameterKey, ParameterValue: env.APPLE_SIGNIN_SERVICES_ID}
      elif .ParameterKey == "AppleSignInTeamId" then {ParameterKey: .ParameterKey, ParameterValue: env.APPLE_SIGNIN_TEAM_ID}
      elif .ParameterKey == "AppleSignInKeyId" then {ParameterKey: .ParameterKey, ParameterValue: env.APPLE_SIGNIN_KEY_ID}
      elif .ParameterKey == "AppleSignInPrivateKey" then {ParameterKey: .ParameterKey, ParameterValue: env.APPLE_SIGNIN_PRIVATE_KEY}
      else {ParameterKey: .ParameterKey, UsePreviousValue: true}
      end
    )
  ' > "$PARAMS_FILE"

unset APPLE_SIGNIN_PRIVATE_KEY APPLE_SIGNIN_SERVICES_ID APPLE_SIGNIN_TEAM_ID APPLE_SIGNIN_KEY_ID

CHANGE_SET_NAME="apple-signin-isolated-$(date +%s)"
echo "Creating change set $CHANGE_SET_NAME..." >&2
aws cloudformation create-change-set \
  --stack-name "$STACK_NAME" \
  --region "$REGION" \
  --change-set-name "$CHANGE_SET_NAME" \
  --template-url "$TEMPLATE_URL" \
  --parameters "file://$PARAMS_FILE" \
  --capabilities CAPABILITY_IAM >/dev/null

echo "Waiting for change set to finish computing..." >&2
aws cloudformation wait change-set-create-complete \
  --stack-name "$STACK_NAME" --change-set-name "$CHANGE_SET_NAME" --region "$REGION" || true

echo ""
echo "=== Change set summary ==="
aws cloudformation describe-change-set \
  --stack-name "$STACK_NAME" --change-set-name "$CHANGE_SET_NAME" --region "$REGION" \
  --query 'Changes[].ResourceChange.{Action:Action,Logical:LogicalResourceId,Type:ResourceType,Replacement:Replacement}' \
  --output table

STATUS="$(aws cloudformation describe-change-set --stack-name "$STACK_NAME" --change-set-name "$CHANGE_SET_NAME" --region "$REGION" --query 'Status' --output text)"
REASON="$(aws cloudformation describe-change-set --stack-name "$STACK_NAME" --change-set-name "$CHANGE_SET_NAME" --region "$REGION" --query 'StatusReason' --output text 2>/dev/null || true)"
ARN="$(aws cloudformation describe-change-set --stack-name "$STACK_NAME" --change-set-name "$CHANGE_SET_NAME" --region "$REGION" --query 'ChangeSetId' --output text)"

echo ""
echo "Status: $STATUS"
[[ -n "$REASON" && "$REASON" != "None" ]] && echo "Reason: $REASON"
echo "Change set ARN: $ARN"
echo ""
echo "Nothing has been deployed. After you review the summary above, execute with:"
echo "  aws cloudformation execute-change-set --change-set-name '$ARN' --region $REGION"
