#!/usr/bin/env bash
# Example local verification script executed by .agents/hooks/loop-gate.sh.
# Customize for your application stack (keep all checks strictly local/offline).
set -euo pipefail

echo "[verify] Running local checks..."

if [ -f package.json ]; then
  npm run lint --if-present
  npm run typecheck --if-present
  npm test --if-present
fi

if command -v terraform >/dev/null 2>&1 && compgen -G "*.tf" >/dev/null; then
  terraform fmt -check -recursive
  terraform init -backend=false -input=false >/dev/null
  terraform validate
fi

echo "[verify] All local checks passed."
