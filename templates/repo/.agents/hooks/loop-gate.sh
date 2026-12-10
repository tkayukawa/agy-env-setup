#!/usr/bin/env bash
# Stop hook for Antigravity CLI.
# Active only when .agents/loop/ACTIVE exists (or AGY_LOOP_ACTIVE=1).
# Uses conversationId-scoped counters so parallel herdr sessions do not collide.
set -euo pipefail

input=$(cat)
ws=$(jq -r '.workspacePaths[0] // .cwd // "."' <<<"$input")
if [ -d "$ws/.agy-local" ]; then
  state="$ws/.agy-local/loop"
else
  state="$ws/.agents/loop"
fi

stop() {
  echo '{"decision": "stop"}'
  exit 0
}

if [ "${AGY_LOOP_ACTIVE:-0}" != "1" ] && [ ! -f "$state/ACTIVE" ]; then
  stop
fi
[ -f "$state/STOP" ] && stop

case "$(jq -r '.terminationReason // ""' <<<"$input")" in
  USER_CANCELED|ERROR|MAX_TOKEN_BUDGET_EXCEEDED|MAX_INVOCATIONS|MAX_FORCED_INVOCATIONS)
    stop
    ;;
esac

cid=$(jq -r '.conversationId // "default"' <<<"$input" | tr -cd '[:alnum:]_-')
[ -z "$cid" ] && cid="default"
mkdir -p "$state"
count_file="$state/${cid}.count"
max="${LOOP_MAX_ITERATIONS:-8}"

# Tamper check on governance/verification files
out=""
if git -C "$ws" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if ! git -C "$ws" diff --quiet HEAD -- .agents scripts/verify.sh scripts/cloud-exec.sh AGENTS.md 2>/dev/null; then
    out="Protected files (.agents/, scripts/verify.sh, scripts/cloud-exec.sh, AGENTS.md) were modified. Revert those changes."
  fi
fi

if [ -z "$out" ]; then
  verify_script=""
  if [ -x "$ws/.agy-local/verify.sh" ]; then
    verify_script="$ws/.agy-local/verify.sh"
  elif [ -x "$ws/scripts/verify.sh" ]; then
    verify_script="$ws/scripts/verify.sh"
  fi

  if [ -z "$verify_script" ]; then
    # Nothing to verify in this repo; do not trap the agent in an unsolvable loop.
    rm -f "$count_file"
    stop
  elif out=$(cd "$ws" && "$verify_script" 2>&1); then
    rm -f "$count_file"
    stop
  fi
fi

n=$(( $(cat "$count_file" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$count_file"

if [ "$n" -gt "$max" ]; then
  {
    echo "# BLOCKED $(date -Iseconds)"
    echo "Session: $cid"
    echo "Reached max loop iterations ($max). Last verification output:"
    echo '```'
    tail -n 40 <<<"$out"
    echo '```'
  } > "$state/${cid}.BLOCKED.md"
  stop
fi

jq -n --arg r "Verification failed ($n/$max). Fix the root cause without weakening tests or altering protected files:
$(tail -n 60 <<<"$out")" '{decision: "continue", reason: $r}'
