#!/usr/bin/env bash
# Installs the agy-env-setup governance kit into a target customer application repository.
# Safe by design: never overwrites an existing .agents/cloud-policy.json or scripts/verify.sh.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
TPL_DIR="$KIT_ROOT/templates/repo"

FORCE=0
TARGET_DIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --force)
      FORCE=1
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--force] <target-repo-dir>"
      exit 0
      ;;
    *)
      TARGET_DIR="$1"
      shift
      ;;
  esac
done

[ -n "$TARGET_DIR" ] || { echo "Error: <target-repo-dir> is required." >&2; exit 2; }
[ -d "$TARGET_DIR" ] || { echo "Error: directory not found: $TARGET_DIR" >&2; exit 2; }

TARGET_DIR=$(cd "$TARGET_DIR" && pwd)

mkdir -p "$TARGET_DIR/.agents/hooks" \
         "$TARGET_DIR/.agents/skills/cloud-ops" \
         "$TARGET_DIR/.agents/skills/herdr-worker" \
         "$TARGET_DIR/scripts"

cp "$TPL_DIR/.agents/hooks.json" "$TARGET_DIR/.agents/hooks.json"
cp "$TPL_DIR/.agents/hooks/"*.sh "$TARGET_DIR/.agents/hooks/"
cp "$TPL_DIR/.agents/cloud-policy.example.json" "$TARGET_DIR/.agents/cloud-policy.example.json"
cp "$TPL_DIR/.agents/skills/cloud-ops/SKILL.md" "$TARGET_DIR/.agents/skills/cloud-ops/SKILL.md"
cp "$TPL_DIR/.agents/skills/herdr-worker/SKILL.md" "$TARGET_DIR/.agents/skills/herdr-worker/SKILL.md"
cp "$TPL_DIR/scripts/cloud-exec.sh" "$TARGET_DIR/scripts/cloud-exec.sh"

if [ ! -f "$TARGET_DIR/scripts/verify.sh" ] || [ "$FORCE" -eq 1 ]; then
  cp "$TPL_DIR/scripts/verify.example.sh" "$TARGET_DIR/scripts/verify.sh"
fi

if [ ! -f "$TARGET_DIR/AGENTS.md" ] || [ "$FORCE" -eq 1 ]; then
  cp "$TPL_DIR/AGENTS.md" "$TARGET_DIR/AGENTS.md"
else
  echo "[skip] $TARGET_DIR/AGENTS.md exists (use --force to overwrite)"
fi

chmod +x "$TARGET_DIR/.agents/hooks/"*.sh "$TARGET_DIR/scripts/cloud-exec.sh"
[ -f "$TARGET_DIR/scripts/verify.sh" ] && chmod +x "$TARGET_DIR/scripts/verify.sh"

# Ensure runtime files are ignored in the target repository
GITIGNORE="$TARGET_DIR/.gitignore"
touch "$GITIGNORE"
for entry in ".agents/logs/" ".agents/loop/" "*.tfplan" "tfplan"; do
  if ! grep -qxF "$entry" "$GITIGNORE"; then
    echo "$entry" >> "$GITIGNORE"
  fi
done

echo "Installed agy-env-setup kit into: $TARGET_DIR"
if [ ! -f "$TARGET_DIR/.agents/cloud-policy.json" ]; then
  echo "Next: copy .agents/cloud-policy.example.json -> .agents/cloud-policy.json and set customer sandbox/dev IDs."
fi
