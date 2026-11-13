#!/usr/bin/env bash
# Builds a CloudFormation change set that wires your real Sign in with Apple
# credentials (backend/.env.apple, gitignored) into the existing
# AppleIdentityProvider resource in template.yaml - without ever putting the
# private key on the command line, in shell history, or in a log.
#
# Do NOT run this with `bash -x` or `set -x` - that would echo every
# expanded variable, including the private key, to your terminal.
#
# Usage: backend/scripts/apple-signin-preview.sh
# Prints a change-set summary and the change-set ARN. Nothing is executed
# here - review the summary, then run:
#   aws cloudformation execute-change-set --change-set-name '<arn>' --region us-east-1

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
    echo "Check the multi-line quoting in backend/$ENV_FILE against .env.apple.example." >&2
    exit 1
    ;;
esac

PACKAGED_TEMPLATE="$(mktemp "${TMPDIR:-/tmp}/lifemaxxing-packaged.XXXXXX")"
PARAMS_FILE="$(mktemp "${TMPDIR:-/tmp}/lifemaxxing-params.XXXXXX")"
chmod 600 "$PARAMS_FILE"
trap 'rm -f "$PACKAGED_TEMPLATE" "$PARAMS_FILE"' EXIT

echo "Building..." >&2
sam build >/dev/null

echo "Packaging (uploading Lambda code, not secrets, to S3)..." >&2
sam package --s3-bucket "$S3_BUCKET" --output-template-file "$PACKAGED_TEMPLATE" --region "$REGION" >/dev/null

TEMPLATE_KEY="lifemaxxing-backend/apple-signin-changeset-$(date +%s).yaml"
aws s3 cp "$PACKAGED_TEMPLATE" "s3://$S3_BUCKET/$TEMPLATE_KEY" --region "$REGION" >/dev/null
rm -f "$PACKAGED_TEMPLATE"
TEMPLATE_URL="https://${S3_BUCKET}.s3.${REGION}.amazonaws.com/${TEMPLATE_KEY}"

echo "Preparing parameters (secrets are read from the environment, never from argv)..." >&2
CURRENT_PARAMS_JSON="$(aws cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$REGION" --query 'Stacks[0].Parameters' --output json)"

# jq reads the secret values via `env.*` inside the filter, not via --arg -
# --arg would put them in jq's own process argument list (visible to `ps`
# while it runs), which is exactly what we're avoiding.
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

CHANGE_SET_NAME="apple-signin-$(date +%s)"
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
