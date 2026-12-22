#!/usr/bin/env bash
# Deploys to the isolated lifemaxxing-backend-dev stack. No confirmation
# beyond SAM's own changeset review (confirm_changeset = true in
# samconfig.toml's [dev.deploy.parameters]) - this stack holds no real user
# data, so there's nothing to add friction against. Iterate freely.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

sam build
sam deploy --config-env dev
