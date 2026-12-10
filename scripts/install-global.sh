#!/usr/bin/env bash
# Installs agy-env-setup hooks, skills, global rules, and cloud-exec.sh into ~/.gemini/config/
# so customer repositories do NOT need any tracked Antigravity files.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
TPL_DIR="$KIT_ROOT/templates/repo"
GLOBAL_DIR="${AGY_GLOBAL_CONFIG_DIR:-$HOME/.gemini/config}"

mkdir -p "$GLOBAL_DIR/hooks" \
         "$GLOBAL_DIR/scripts" \
         "$GLOBAL_DIR/skills/cloud-ops" \
         "$GLOBAL_DIR/skills/herdr-worker"

cp "$TPL_DIR/.agents/hooks.json" "$GLOBAL_DIR/hooks.json"
cp "$TPL_DIR/.agents/hooks/"*.sh "$GLOBAL_DIR/hooks/"
cp "$TPL_DIR/scripts/cloud-exec.sh" "$GLOBAL_DIR/scripts/cloud-exec.sh"
cp "$TPL_DIR/.agents/skills/cloud-ops/SKILL.md" "$GLOBAL_DIR/skills/cloud-ops/SKILL.md"
cp "$TPL_DIR/.agents/skills/herdr-worker/SKILL.md" "$GLOBAL_DIR/skills/herdr-worker/SKILL.md"

if [ -f "$GLOBAL_DIR/GEMINI.md" ]; then
  cp "$GLOBAL_DIR/GEMINI.md" "$GLOBAL_DIR/GEMINI.md.bak"
fi
cp "$TPL_DIR/AGENTS.md" "$GLOBAL_DIR/GEMINI.md"

chmod +x "$GLOBAL_DIR/hooks/"*.sh "$GLOBAL_DIR/scripts/cloud-exec.sh"

# Also update ~/.gemini/antigravity-cli/settings.json safely
"$SCRIPT_DIR/install-cli-settings.sh"

echo ""
echo "[OK] Installed agy-env-setup globally into: $GLOBAL_DIR"
echo "     Hooks  : $GLOBAL_DIR/hooks.json"
echo "     Broker : $GLOBAL_DIR/scripts/cloud-exec.sh"
echo "     Rules  : $GLOBAL_DIR/GEMINI.md"
echo "     Skills : cloud-ops, herdr-worker"
echo ""
echo "Next: inside each customer repo, run:"
echo "  $SCRIPT_DIR/init-repo-local.sh <target-repo-dir>"
echo "  (uses .git/info/exclude + .agy-local/ so git status stays completely clean)"
