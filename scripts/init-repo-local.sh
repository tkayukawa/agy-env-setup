#!/usr/bin/env bash
# Initializes ONLY .agy-local/ (cloud-policy.json + verify.sh) inside a target git repository
# and excludes .agy-local/ via .git/info/exclude (never modifies .gitignore or tracked files).
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
TPL_DIR="$KIT_ROOT/templates/repo"

[ $# -ge 1 ] || { echo "Usage: $0 <target-git-repo-dir>" >&2; exit 2; }
TARGET_DIR=$(cd "$1" && pwd)

[ -d "$TARGET_DIR/.git" ] || { echo "Error: $TARGET_DIR is not a git repository root (.git missing)." >&2; exit 1; }

EXCLUDE_FILE="$TARGET_DIR/.git/info/exclude"
mkdir -p "$(dirname "$EXCLUDE_FILE")"
touch "$EXCLUDE_FILE"
if ! grep -qxF ".agy-local/" "$EXCLUDE_FILE"; then
  echo ".agy-local/" >> "$EXCLUDE_FILE"
fi

mkdir -p "$TARGET_DIR/.agy-local"
cp "$TPL_DIR/.agents/cloud-policy.example.json" "$TARGET_DIR/.agy-local/cloud-policy.example.json"

if [ ! -f "$TARGET_DIR/.agy-local/verify.sh" ]; then
  cp "$TPL_DIR/scripts/verify.example.sh" "$TARGET_DIR/.agy-local/verify.sh"
fi
chmod +x "$TARGET_DIR/.agy-local/verify.sh"

echo "[OK] Initialized untracked .agy-local/ in: $TARGET_DIR"
echo "     Excluded via: $EXCLUDE_FILE (git status remains clean)"
if [ ! -f "$TARGET_DIR/.agy-local/cloud-policy.json" ]; then
  echo "Next: create $TARGET_DIR/.agy-local/cloud-policy.json from cloud-policy.example.json"
fi
