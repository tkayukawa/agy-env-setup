#!/usr/bin/env bash
# Unit tests for templates/repo/.agents/hooks/guard-tools.sh and loop-gate.sh
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
export AGY_AGENT_ROLE=lead
unset AGY_LOOP_ACTIVE || true
GUARD="$ROOT/templates/repo/.agents/hooks/guard-tools.sh"
LOOP_GATE="$ROOT/templates/repo/.agents/hooks/loop-gate.sh"
SESSION_INIT="$ROOT/templates/repo/.agents/hooks/session-init.sh"

pass=0
fail=0

assert_decision() {
  local desc="$1"
  local expected="$2"
  local payload="$3"
  local env_prefix="${4:-}"

  local out actual
  if [ -n "$env_prefix" ]; then
    out=$(env "$env_prefix" "$GUARD" <<<"$payload")
  else
    out=$("$GUARD" <<<"$payload")
  fi
  actual=$(jq -r '.decision // "EMPTY"' <<<"$out")
  if [ "$actual" = "$expected" ]; then
    echo "[PASS] $desc -> $actual"
    pass=$((pass + 1))
  else
    echo "[FAIL] $desc: expected '$expected', got '$actual' (raw: $out)" >&2
    fail=$((fail + 1))
  fi
}

cmd_payload() {
  local cmd="$1"
  local bypass="${2:-false}"
  jq -cn --arg c "$cmd" --argjson b "$bypass" \
    '{toolCall:{id:"t1",name:"run_command",args:{CommandLine:$c,BypassSandbox:$b}},workspacePaths:["/tmp/ws"],cwd:"/tmp/ws",conversationId:"conv1"}'
}

write_payload() {
  local path="$1"
  jq -cn --arg p "$path" \
    '{toolCall:{id:"t2",name:"write_file",args:{Path:$p}},workspacePaths:["/tmp/ws"],cwd:"/tmp/ws",conversationId:"conv1"}'
}

# 1. Local loop commands pass through
assert_decision "npm test passes through" "allow" "$(cmd_payload 'npm test')"
assert_decision "git status passes through" "allow" "$(cmd_payload 'git status')"
assert_decision "terraform fmt passes through" "allow" "$(cmd_payload 'terraform fmt -check')"
assert_decision "terraform validate passes through" "allow" "$(cmd_payload 'terraform validate')"
assert_decision "terraform init -backend=false passes through" "allow" "$(cmd_payload 'terraform init -backend=false')"

# 2. Direct cloud / infra / remote commands are denied
assert_decision "direct aws blocked" "deny" "$(cmd_payload 'aws s3 ls')"
assert_decision "direct gcloud blocked" "deny" "$(cmd_payload 'gcloud run services list')"
assert_decision "direct terraform plan blocked" "deny" "$(cmd_payload 'terraform plan')"
assert_decision "direct terraform apply blocked" "deny" "$(cmd_payload 'terraform apply tfplan')"
assert_decision "direct docker blocked" "deny" "$(cmd_payload 'docker build .')"
assert_decision "direct git push blocked" "deny" "$(cmd_payload 'git push origin feat')"
assert_decision "BypassSandbox blocked for normal command" "deny" "$(cmd_payload 'ls -la' true)"
assert_decision "credential directory read blocked" "deny" "$(cmd_payload 'cat ~/.aws/credentials')"
assert_decision "env-prefixed aws bypass blocked" "deny" "$(cmd_payload 'FOO=1 aws sts get-caller-identity')"

# 3. Protected file edits denied
assert_decision "write to .agents/hooks.json blocked" "deny" "$(write_payload '.agents/hooks.json')"
assert_decision "write to .agy-local/cloud-policy.json blocked" "deny" "$(write_payload '.agy-local/cloud-policy.json')"
assert_decision "write to .agy-local/verify.sh blocked" "deny" "$(write_payload '/tmp/ws/.agy-local/verify.sh')"
assert_decision "write to scripts/cloud-exec.sh blocked" "deny" "$(write_payload 'scripts/cloud-exec.sh')"
assert_decision "write to scripts/verify.sh blocked" "deny" "$(write_payload '/tmp/ws/scripts/verify.sh')"
assert_decision "write to AGENTS.md blocked" "deny" "$(write_payload 'AGENTS.md')"
assert_decision "normal src edit allowed" "allow" "$(write_payload 'src/app.ts')"

# 4. cloud-exec.sh gating (force_ask for lead, deny for worker, deny if chained)
assert_decision "clean cloud-exec.sh forces ask for lead" "force_ask" \
  "$(cmd_payload './scripts/cloud-exec.sh --env sandbox --role reader --reason "check" -- aws ecs list-clusters' true)"
assert_decision "global cloud-exec.sh forces ask for lead" "force_ask" \
  "$(cmd_payload '~/.gemini/config/scripts/cloud-exec.sh --env sandbox --role reader --reason "check" -- gcloud projects list' true)"
assert_decision "cloud-exec.sh denied for worker" "deny" \
  "$(cmd_payload './scripts/cloud-exec.sh --env sandbox --role reader --reason "check" -- aws ecs list-clusters' true)" \
  "AGY_AGENT_ROLE=worker"
assert_decision "chained cloud-exec.sh denied" "deny" \
  "$(cmd_payload './scripts/cloud-exec.sh --env sandbox --role reader --reason "x" -- aws s3 ls; rm -rf /' true)"

# 4b. herdr orchestration gating (allowed for lead, deny for worker, deny if chained)
assert_decision "herdr allowed for lead in sandbox" "allow" \
  "$(cmd_payload 'herdr agent list' false)"
assert_decision "herdr allowed for lead with BypassSandbox" "allow" \
  "$(cmd_payload 'herdr agent list' true)"
assert_decision "herdr denied for worker" "deny" \
  "$(cmd_payload 'herdr agent list' false)" \
  "AGY_AGENT_ROLE=worker"
assert_decision "chained herdr denied" "deny" \
  "$(cmd_payload 'herdr agent list && rm -rf /' false)"

# 5. Stop hook loop-gate.sh tests in a temp git repo
TMP_WS=$(mktemp -d)
trap 'rm -rf "$TMP_WS"' EXIT
git -C "$TMP_WS" init -q
git -C "$TMP_WS" config user.email "test@example.com"
git -C "$TMP_WS" config user.name "Test"
mkdir -p "$TMP_WS/.agents/loop" "$TMP_WS/scripts"
cat > "$TMP_WS/scripts/verify.sh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$TMP_WS/scripts/verify.sh"
git -C "$TMP_WS" add .
git -C "$TMP_WS" commit -qm "init"
touch "$TMP_WS/.agents/loop/ACTIVE"

stop_payload=$(jq -cn --arg ws "$TMP_WS" '{workspacePaths:[$ws],cwd:$ws,conversationId:"sess-a",terminationReason:"NO_TOOL_CALL"}')
out=$(LOOP_MAX_ITERATIONS=2 "$LOOP_GATE" <<<"$stop_payload")
dec=$(jq -r '.decision' <<<"$out")
if [ "$dec" = "continue" ]; then
  echo "[PASS] loop-gate continues on verify failure (1/2)"
  pass=$((pass + 1))
else
  echo "[FAIL] loop-gate expected continue, got $dec ($out)" >&2
  fail=$((fail + 1))
fi

# Iteration 2 -> continue, iteration 3 -> >2 -> BLOCKED and stop
LOOP_MAX_ITERATIONS=2 "$LOOP_GATE" <<<"$stop_payload" >/dev/null
out3=$(LOOP_MAX_ITERATIONS=2 "$LOOP_GATE" <<<"$stop_payload")
dec3=$(jq -r '.decision' <<<"$out3")
if [ "$dec3" = "stop" ] && [ -f "$TMP_WS/.agents/loop/sess-a.BLOCKED.md" ]; then
  echo "[PASS] loop-gate stops and writes session-scoped BLOCKED.md after max iterations"
  pass=$((pass + 1))
else
  echo "[FAIL] loop-gate max iterations failed ($out3)" >&2
  fail=$((fail + 1))
fi

# 6. SessionStart hook injects AGY_AGENT_ROLE
sess_out=$(AGY_AGENT_ROLE=worker bash "$SESSION_INIT" <<<'{"cwd":"/tmp/wt"}')
if jq -e '.injectSteps[0].systemMessage.systemMessage | contains("AGY_AGENT_ROLE=worker")' <<<"$sess_out" >/dev/null; then
  echo "[PASS] session-init injects AGY_AGENT_ROLE=worker"
  pass=$((pass + 1))
else
  echo "[FAIL] session-init output unexpected: $sess_out" >&2
  fail=$((fail + 1))
fi

echo ""
echo "Hook tests summary: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
