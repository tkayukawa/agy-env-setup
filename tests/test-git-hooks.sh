#!/usr/bin/env bash
# Unit tests for scripts/install-git-hooks.sh (pre-commit secret & forbidden-term guard)
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

TMP_REPO=$(mktemp -d)
TERMS_FILE=$(mktemp)
trap 'rm -rf "$TMP_REPO" "$TERMS_FILE"' EXIT

git -C "$TMP_REPO" init -q
git -C "$TMP_REPO" config user.email "test@example.com"
git -C "$TMP_REPO" config user.name "Test"

"$ROOT/scripts/install-git-hooks.sh" "$TMP_REPO" >/dev/null

pass=0
fail=0

expect_commit_ok() {
  local desc="$1"
  if git -C "$TMP_REPO" commit -qm "$desc" >/dev/null 2>&1; then
    echo "[PASS] $desc"
    pass=$((pass + 1))
  else
    echo "[FAIL] expected commit OK: $desc" >&2
    fail=$((fail + 1))
  fi
}

expect_commit_fail() {
  local desc="$1"
  if AGY_FORBIDDEN_TERMS_FILE="$TERMS_FILE" git -C "$TMP_REPO" commit -qm "$desc" >/dev/null 2>&1; then
    echo "[FAIL] expected pre-commit BLOCK but succeeded: $desc" >&2
    fail=$((fail + 1))
  else
    echo "[PASS] $desc (blocked)"
    pass=$((pass + 1))
  fi
}

# 1. Safe commit succeeds
echo "hello" > "$TMP_REPO/README.md"
git -C "$TMP_REPO" add README.md
expect_commit_ok "normal README commit"

# 2. Forbidden file name (terraform.tfvars) blocked even with git add -f
echo 'project_id = "dummy"' > "$TMP_REPO/terraform.tfvars"
git -C "$TMP_REPO" add -f terraform.tfvars
expect_commit_fail "terraform.tfvars blocked"
git -C "$TMP_REPO" reset -q HEAD terraform.tfvars
rm -f "$TMP_REPO/terraform.tfvars"

# 3. Secret token pattern blocked (split literal so this test file itself isn't flagged)
printf 'AWS_KEY="AKIA%s"\n' "IOSFODNN7EXAMPLE" > "$TMP_REPO/leak.txt"
git -C "$TMP_REPO" add leak.txt
expect_commit_fail "AWS key pattern blocked"
git -C "$TMP_REPO" reset -q HEAD leak.txt
rm -f "$TMP_REPO/leak.txt"

# 4. Private forbidden-terms.txt match blocked
cat > "$TERMS_FILE" <<'EOF'
# Private IDs that must never be committed
my-secret-gcp-project-999
EOF
echo 'project = "my-secret-gcp-project-999"' > "$TMP_REPO/note.md"
git -C "$TMP_REPO" add note.md
expect_commit_fail "private forbidden term blocked"
git -C "$TMP_REPO" reset -q HEAD note.md
rm -f "$TMP_REPO/note.md"

echo ""
echo "Git hooks tests summary: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
