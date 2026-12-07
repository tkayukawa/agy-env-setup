#!/usr/bin/env bash
# SessionStart hook for Antigravity CLI.
# Injects the current session role (AGY_AGENT_ROLE=lead|worker) at startup
# so the agent does not need to run `printenv AGY_AGENT_ROLE`.
set -euo pipefail

input=$(cat)
role="${AGY_AGENT_ROLE:-lead}"
ws_cwd=$(jq -r '.cwd // .workspacePaths[0] // "."' <<<"$input")

jq -cn \
  --arg msg "Session initialized: AGY_AGENT_ROLE=${role} (cwd: ${ws_cwd}). Follow AGENTS.md rules for '${role}' sessions." \
  '{injectSteps: [{systemMessage: {systemMessage: $msg}}]}'
