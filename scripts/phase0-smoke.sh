#!/usr/bin/env bash
# Phase 0 local environment smoke check.
set -euo pipefail

echo "=== Phase 0 Environment Check ==="
for tool in agy herdr jq git aws gcloud terraform; do
  if command -v "$tool" >/dev/null 2>&1; then
    echo "[OK] $tool -> $(command -v "$tool")"
  else
    echo "[MISSING] $tool"
  fi
done

echo ""
echo "=== Antigravity CLI Settings ==="
SETTINGS="$HOME/.gemini/antigravity-cli/settings.json"
if [ -f "$SETTINGS" ]; then
  echo "[OK] Found $SETTINGS"
  jq '{agentMode, toolPermission, enableTerminalSandbox, allowNonWorkspaceAccess}' "$SETTINGS" || true
else
  echo "[WARN] $SETTINGS not found yet. Copy config/antigravity-cli.settings.example.json."
fi

echo ""
echo "=== Workspace Hooks Check ==="
if [ -f ".agents/hooks.json" ]; then
  jq empty .agents/hooks.json && echo "[OK] .agents/hooks.json valid JSON"
else
  echo "[INFO] Run ./scripts/init-repo.sh <target-repo> inside a customer repo to install .agents/hooks.json."
fi
