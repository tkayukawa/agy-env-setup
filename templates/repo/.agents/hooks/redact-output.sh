#!/usr/bin/env bash
# PostToolUse hook (matcher: run_command).
# Best-effort audit warning if command failed or if a cloud-exec call ran.
set -euo pipefail

input=$(cat)
cmd=$(jq -r '.toolCall.args.CommandLine // ""' <<<"$input")

# Note: PostToolUse input does not include stdout of the tool call,
# so primary secret protection relies on cloud-exec.sh NOT printing tokens
# and keeping credentials out of files. If someone tries to echo tokens directly,
# we can blank out suspicious token-printing invocations.
if grep -Eiq '(print-access-token|assume-role|AWS_SESSION_TOKEN|AWS_SECRET_ACCESS_KEY|CLOUDSDK_AUTH_ACCESS_TOKEN)' <<<"$cmd"; then
  echo '{"overwriteResult": "[REDACTED: potential credential-printing command output suppressed by PostToolUse policy]"}'
  exit 0
fi

echo '{}'
