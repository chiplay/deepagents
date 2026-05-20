#!/usr/bin/env bash
# Substitute ${VAR} placeholders in mcp.json.template using values from .env,
# writing the result to mcp.json (gitignored). Run after editing .env and
# whenever you rotate keys, before `deepagents deploy`.
#
# This is a *workaround* for the deepagents-deploy MCP loader not expanding
# ${VAR} in header values. See:
#   - issue: https://github.com/langchain-ai/deepagents/issues/3507
#   - PR:    https://github.com/langchain-ai/deepagents/pull/3506
# Once the PR lands, you can delete this script, rename mcp.json.template
# back to mcp.json (and re-commit it with ${VAR} placeholders), and let
# deepagents do the substitution itself at deploy time.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -f .env ]; then
  echo "error: .env not found in $(pwd)"; exit 1
fi
set -a; source ./.env; set +a
envsubst < mcp.json.template > mcp.json
echo "wrote mcp.json (resolved from mcp.json.template + .env; kept out of git)"
