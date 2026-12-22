#!/usr/bin/env bash
# Deploys to the real, live lifemaxxing-backend stack - real Cognito users,
# real DynamoDB data. Requires typing the exact stack name before anything
# runs, on top of SAM's own changeset review (confirm_changeset = true in
# samconfig.toml's [default.deploy.parameters]). This is the deliberate
# friction point for "never deploy to production without explicit
# authorization" - do not add a flag that skips the prompt non-interactively.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

STACK_NAME="lifemaxxing-backend"

echo "You are about to deploy to PRODUCTION ($STACK_NAME) - real users, real data."
read -r -p "Type the stack name exactly to confirm, or anything else to abort: " confirmation < /dev/tty

if [[ "$confirmation" != "$STACK_NAME" ]]; then
  echo "Aborted - input did not match \"$STACK_NAME\"." >&2
  exit 1
fi

sam build
sam deploy
