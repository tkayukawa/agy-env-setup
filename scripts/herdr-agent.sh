#!/usr/bin/env bash
# Launches isolated Antigravity CLI (agy --sandbox) sessions for herdr multi-agent workflows.
# - lead: runs in the main repo checkout with AGY_AGENT_ROLE=lead (can request JIT cloud-exec.sh).
# - worker: creates an isolated git worktree and runs with AGY_AGENT_ROLE=worker (local loop only).
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  ./scripts/herdr-agent.sh lead <repo-dir> [agy-extra-args...]
  ./scripts/herdr-agent.sh worker <repo-dir> <task-id> [base-ref]

Examples:
  ./scripts/herdr-agent.sh lead ~/clients/acme/web-app
  ./scripts/herdr-agent.sh worker ~/clients/acme/web-app feat-login main
EOF
  exit 2
}

[ $# -ge 2 ] || usage
MODE="$1"
REPO_DIR=$(cd "$2" && pwd)
shift 2

REPO_NAME=$(basename "$REPO_DIR")

case "$MODE" in
  lead)
    echo "[herdr-agent] Starting LEAD session in $REPO_DIR"
    cd "$REPO_DIR"
    exec env AGY_AGENT_ROLE=lead AGY_LOOP_ACTIVE=0 agy --sandbox "$@"
    ;;

  worker)
    [ $# -ge 1 ] || usage
    TASK_ID=$(tr -cd '[:alnum:]_-' <<<"$1")
    BASE_REF="${2:-HEAD}"
    [ -n "$TASK_ID" ] || { echo "Invalid task-id" >&2; exit 2; }

    WT_BASE="$(dirname "$REPO_DIR")/.worktrees"
    WT_DIR="$WT_BASE/${REPO_NAME}-${TASK_ID}"
    BRANCH="agent/${TASK_ID}"

    mkdir -p "$WT_BASE"
    if [ ! -d "$WT_DIR" ]; then
      if git -C "$REPO_DIR" show-ref --verify --quiet "refs/heads/$BRANCH"; then
        git -C "$REPO_DIR" worktree add "$WT_DIR" "$BRANCH"
      else
        git -C "$REPO_DIR" worktree add -b "$BRANCH" "$WT_DIR" "$BASE_REF"
      fi
    fi

    # Copy untracked .agents/cloud-policy.json if present (though workers cannot invoke cloud-exec.sh)
    echo "[herdr-agent] Worker worktree ready: $WT_DIR (branch: $BRANCH)"
    echo "[herdr-agent] Starting WORKER session (AGY_AGENT_ROLE=worker, isolated COMPOSE_PROJECT_NAME)"
    cd "$WT_DIR"
    exec env \
      AGY_AGENT_ROLE=worker \
      AGY_LOOP_ACTIVE=1 \
      COMPOSE_PROJECT_NAME="${REPO_NAME}_${TASK_ID}" \
      agy --sandbox --mode accept-edits
    ;;

  *)
    usage
    ;;
esac
