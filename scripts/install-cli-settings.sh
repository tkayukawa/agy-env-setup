#!/usr/bin/env bash
# Safely merges config/antigravity-cli.settings.example.json into ~/.gemini/antigravity-cli/settings.json
# while preserving existing keys such as trustedWorkspaces.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
TEMPLATE="$KIT_ROOT/config/antigravity-cli.settings.example.json"
STATUSLINE_SRC="$KIT_ROOT/config/statusline.sh"
TARGET="${AGY_SETTINGS_PATH:-$HOME/.gemini/antigravity-cli/settings.json}"
STATUSLINE_DST="$(dirname "$TARGET")/statusline.sh"

[ -f "$TEMPLATE" ] || { echo "Template not found: $TEMPLATE" >&2; exit 1; }
jq empty "$TEMPLATE" >/dev/null

mkdir -p "$(dirname "$TARGET")"
if [ -f "$STATUSLINE_SRC" ]; then
  cp "$STATUSLINE_SRC" "$STATUSLINE_DST"
  chmod +x "$STATUSLINE_DST"
  echo "[OK] Installed statusline script to $STATUSLINE_DST"
fi
if [ -f "$TARGET" ]; then
  cp "$TARGET" "${TARGET}.bak"
  echo "[OK] Backed up existing settings to ${TARGET}.bak"
else
  echo '{}' > "$TARGET"
fi

TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT

jq -s '.[0] * .[1]' "$TARGET" "$TEMPLATE" > "$TMP"
jq empty "$TMP" >/dev/null
mv "$TMP" "$TARGET"

echo "[OK] Updated $TARGET"
jq '{enableTerminalSandbox, toolPermission, allowNonWorkspaceAccess, trustedWorkspaces, allowCount: (.permissions.allow | length), denyCount: (.permissions.deny | length)}' "$TARGET"
