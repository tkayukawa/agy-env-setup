#!/usr/bin/env bash
# Installs a local Git pre-commit hook (.git/hooks/pre-commit) that prevents secrets,
# sensitive files, and private project IDs from ever entering git commit history.
set -euo pipefail

TARGET_DIR="${1:-.}"
TARGET_DIR=$(cd "$TARGET_DIR" && pwd)

[ -d "$TARGET_DIR/.git" ] || { echo "Error: $TARGET_DIR is not a git repository root (.git missing)." >&2; exit 1; }

HOOK_PATH="$TARGET_DIR/.git/hooks/pre-commit"
if [ -f "$HOOK_PATH" ]; then
  cp "$HOOK_PATH" "${HOOK_PATH}.bak"
  echo "[OK] Backed up existing pre-commit hook to ${HOOK_PATH}.bak"
fi

cat > "$HOOK_PATH" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT=$(git rev-parse --show-toplevel)
cd "$REPO_ROOT"

fail() {
  echo "" >&2
  echo "pre-commit BLOCKED: $*" >&2
  echo "Remove the sensitive file/string before committing." >&2
  exit 1
}

# 1. Block forbidden file names/paths even if force-added with `git add -f`
staged_files=$(git diff --cached --name-only --diff-filter=ACMR)
[ -z "$staged_files" ] && exit 0

while IFS= read -r f; do
  [ -z "$f" ] && continue
  case "$f" in
    *.tfvars.example|*.example.json|.env.example)
      continue
      ;;
  esac
  if grep -Eq '(^|/)(local|work|\.agy-local)(/|$)|\.tfstate(\.|$)|\.tfvars$|\.(pem|key|p12|pfx)$|credentials.*\.json$|service-account.*\.json$|(^|/)\.env(\.|$)|(^|/)cloud-policy\.json$' <<<"$f"; then
    fail "Forbidden sensitive/local file staged: $f"
  fi
done <<<"$staged_files"

# 2. Scan staged diff content with gitleaks (if installed) or built-in regex fallback
if command -v gitleaks >/dev/null 2>&1; then
  if [ -f ".gitleaks.toml" ]; then
    gitleaks protect --staged --redact --config .gitleaks.toml || fail "gitleaks detected a secret in staged changes."
  else
    gitleaks protect --staged --redact || fail "gitleaks detected a secret in staged changes."
  fi
else
  added_lines=$(git diff --cached -U0 --no-color | grep -E '^\+[^+]' || true)
  if [ -n "$added_lines" ]; then
    if grep -Eq '(AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|-----BEGIN [A-Z ]*PRIVATE KEY-----|ghp_[0-9A-Za-z]{36}|github_pat_[0-9A-Za-z_]{20,}|xox[baprs]-[0-9A-Za-z-]{10,})' <<<"$added_lines"; then
      fail "Built-in secret scanner detected a potential key/token in staged changes."
    fi
  fi
fi

# 3. Check optional private forbidden-terms list (stored outside repo)
TERMS_FILE="${AGY_FORBIDDEN_TERMS_FILE:-$HOME/.config/agy-env-setup/forbidden-terms.txt}"
if [ -f "$TERMS_FILE" ]; then
  added_lines="${added_lines:-$(git diff --cached -U0 --no-color | grep -E '^\+[^+]' || true)}"
  if [ -n "$added_lines" ]; then
    while IFS= read -r term; do
      # Skip blank lines and comments
      [[ -z "$term" || "$term" == \#* ]] && continue
      if grep -Fq "$term" <<<"$added_lines"; then
        fail "Forbidden private term from $TERMS_FILE found in staged changes."
      fi
    done <"$TERMS_FILE"
  fi
fi

exit 0
EOF

chmod +x "$HOOK_PATH"
echo "[OK] Installed pre-commit secret guard: $HOOK_PATH"
echo "Optional: add private project IDs or emails (one per line) to ~/.config/agy-env-setup/forbidden-terms.txt"
