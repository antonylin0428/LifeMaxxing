#!/usr/bin/env bash
# Same approach as apple-signin-preview-isolated.sh: fetches the EXACT
# template CloudFormation already has live (`get-template --template-stage
# Original`) and resubmits it byte-for-byte, changing only the two Google
# parameter values. GoogleIdentityProvider (Condition: HasGoogleSignIn) is
# already declared in the live template - it just evaluates to "skip"
# because GoogleOAuthClientId is still blank. Flipping that parameter to a
# real value is the only thing that can change: the new GoogleIdentityProvider
# resource, and CognitoUserPoolClient's SupportedIdentityProviders picking it
# up. No Lambda code, no layer version, no other resource is touched.
#
# Do NOT run this with `bash -x` or `set -x`.
#
# Usage: backend/scripts/google-signin-preview-isolated.sh

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."  # -> backend/

ENV_FILE=".env.google"
STACK_NAME="lifemaxxing-backend"
REGION="us-east-1"
S3_BUCKET="aws-sam-cli-managed-default-samclisourcebucket-dqjaj8l1mus8"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing backend/$ENV_FILE." >&2
  echo "Copy backend/.env.google.example to backend/$ENV_FILE and fill in your real values first." >&2
  exit 1
fi

chmod 600 "$ENV_FILE"

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

for var in GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET; do
  if [[ -z "${!var:-}" ]]; then
    echo "Missing required value: $var (check backend/$ENV_FILE)" >&2
    exit 1
  fi
done

LIVE_TEMPLATE="$(mktemp "${TMPDIR:-/tmp}/lifemaxxing-live-template.XXXXXX")"
PARAMS_FILE="$(mktemp "${TMPDIR:-/tmp}/lifemaxxing-params.XXXXXX")"
chmod 600 "$PARAMS_FILE"
trap 'rm -f "$LIVE_TEMPLATE" "$PARAMS_FILE"' EXIT

echo "Fetching the exact template currently deployed (no local edits included)..." >&2
aws cloudformation get-template --stack-name "$STACK_NAME" --template-stage Original --region "$REGION" --query 'TemplateBody' --output text > "$LIVE_TEMPLATE"

TEMPLATE_KEY="lifemaxxing-backend/google-signin-isolated-$(date +%s).yaml"
aws s3 cp "$LIVE_TEMPLATE" "s3://$S3_BUCKET/$TEMPLATE_KEY" --region "$REGION" >/dev/null
TEMPLATE_URL="https://${S3_BUCKET}.s3.${REGION}.amazonaws.com/${TEMPLATE_KEY}"

echo "Preparing parameters (secrets are read from the environment, never from argv)..." >&2
CURRENT_PARAMS_JSON="$(aws cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$REGION" --query 'Stacks[0].Parameters' --output json)"

# jq reads the secret value via `env.*` inside the filter, not via --arg -
# --arg would put it in jq's own process argument list (visible to `ps`
# while it runs), which is exactly what we're avoiding.
jq -n \
  --argjson current "$CURRENT_PARAMS_JSON" \
  '
  $current
  | map(
      if .ParameterKey == "GoogleOAuthClientId" then {ParameterKey: .ParameterKey, ParameterValue: env.GOOGLE_OAUTH_CLIENT_ID}
      elif .ParameterKey == "GoogleOAuthClientSecret" then {ParameterKey: .ParameterKey, ParameterValue: env.GOOGLE_OAUTH_CLIENT_SECRET}
      else {ParameterKey: .ParameterKey, UsePreviousValue: true}
      end
    )
  ' > "$PARAMS_FILE"

unset GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET

CHANGE_SET_NAME="google-signin-isolated-$(date +%s)"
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
