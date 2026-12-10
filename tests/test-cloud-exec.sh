#!/usr/bin/env bash
# Unit tests for templates/repo/scripts/cloud-exec.sh policy enforcement (--dry-run mode)
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
export AGY_AGENT_ROLE=lead

TMP_REPO=$(mktemp -d)
trap 'rm -rf "$TMP_REPO"' EXIT

git -C "$TMP_REPO" init -q
git -C "$TMP_REPO" config user.email "test@example.com"
git -C "$TMP_REPO" config user.name "Test"
git -C "$TMP_REPO" checkout -qb feature/test-branch
echo "init" > "$TMP_REPO/README.md"
git -C "$TMP_REPO" add README.md
git -C "$TMP_REPO" commit -qm "init"

"$ROOT/scripts/init-repo.sh" "$TMP_REPO" >/dev/null
cp "$TMP_REPO/.agents/cloud-policy.example.json" "$TMP_REPO/.agents/cloud-policy.json"

EXEC="$TMP_REPO/scripts/cloud-exec.sh"
pass=0
fail=0

expect_ok() {
  local desc="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "[PASS] $desc"
    pass=$((pass + 1))
  else
    echo "[FAIL] expected OK: $desc" >&2
    fail=$((fail + 1))
  fi
}

expect_fail() {
  local desc="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "[FAIL] expected DENY but succeeded: $desc" >&2
    fail=$((fail + 1))
  else
    echo "[PASS] $desc (denied)"
    pass=$((pass + 1))
  fi
}

# Allowed dry-runs across sandbox / dev and reader / writer / admin
expect_ok "aws reader describe in sandbox" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- aws ecs describe-clusters
expect_ok "gcloud reader matching sandbox project" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- gcloud run services list --project example-client-sandbox
expect_ok "gcloud reader matching dev project" "$EXEC" --env dev --role reader --reason "test" --dry-run -- gcloud run services list --project example-client-dev
expect_ok "terraform plan under reader in sandbox" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- terraform plan -out=tfplan
expect_ok "terraform -chdir=infra plan under reader in sandbox" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- terraform -chdir=infra plan -out=tfplan
expect_ok "terraform apply tfplan under writer in sandbox" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- terraform apply tfplan
expect_ok "terraform -chdir=infra apply tfplan under writer in sandbox" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- terraform -chdir=infra apply tfplan
expect_ok "terraform apply tfplan under admin in sandbox" "$EXEC" --env sandbox --role admin --reason "test" --dry-run -- terraform apply tfplan
expect_ok "gcloud iam list under admin in sandbox" "$EXEC" --env sandbox --role admin --reason "test" --dry-run -- gcloud iam service-accounts list
expect_ok "docker build under reader" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- docker build -t app:sandbox .
expect_ok "docker push to allowlisted ECR under writer" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- docker push 123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/app:sandbox
expect_ok "git push feature branch under writer" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- git push origin feature/test-branch

# Denied cases
expect_fail "prod environment permanently blocked" "$EXEC" --env prod --role reader --reason "test" --dry-run -- aws s3 ls
expect_fail "worker role blocked" env AGY_AGENT_ROLE=worker "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- aws s3 ls
expect_fail "aws iam blocked under writer" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- aws iam create-user --user-name pwn
expect_fail "aws organizations blocked even under admin" "$EXEC" --env sandbox --role admin --reason "test" --dry-run -- aws organizations list-accounts
expect_fail "gcloud iam blocked under writer" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- gcloud iam service-accounts list
expect_fail "gcloud SA key creation blocked even under admin" "$EXEC" --env sandbox --role admin --reason "test" --dry-run -- gcloud iam service-accounts keys create key.json
expect_fail "admin role in dev blocked when omitted from policy" "$EXEC" --env dev --role admin --reason "test" --dry-run -- gcloud run services list
expect_fail "aws write under reader blocked" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- aws s3 cp a s3://b
expect_fail "gcloud cross-project blocked" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- gcloud run services list --project other-customer-prod
expect_fail "terraform destroy blocked even under admin" "$EXEC" --env sandbox --role admin --reason "test" --dry-run -- terraform destroy
expect_fail "terraform apply -auto-approve blocked" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- terraform apply -auto-approve tfplan
expect_fail "terraform apply without plan file blocked" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- terraform apply
expect_fail "terraform apply under reader blocked" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- terraform apply tfplan
expect_fail "terraform apply in dev blocked by default policy" "$EXEC" --env dev --role writer --reason "test" --dry-run -- terraform apply tfplan
expect_fail "docker --privileged blocked" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- docker run --privileged alpine
expect_fail "docker sock mount blocked" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- docker run -v /var/run/docker.sock:/var/run/docker.sock alpine
expect_fail "docker .aws mount blocked" "$EXEC" --env sandbox --role reader --reason "test" --dry-run -- docker run -v ~/.aws:/root/.aws alpine
expect_fail "docker push to unapproved registry blocked" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- docker push evil.example.com/app:latest
expect_fail "git push to main blocked" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- git push origin main
expect_fail "git push --force blocked" "$EXEC" --env sandbox --role writer --reason "test" --dry-run -- git push --force origin feature/test-branch

# Verify audit log was created
if [ -f "$TMP_REPO/.agents/logs/cloud-audit.jsonl" ]; then
  echo "[PASS] audit log written to .agents/logs/cloud-audit.jsonl"
  pass=$((pass + 1))
else
  echo "[FAIL] audit log missing" >&2
  fail=$((fail + 1))
fi

echo ""
echo "Cloud-exec tests summary: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
