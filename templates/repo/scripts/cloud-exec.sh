#!/usr/bin/env bash
# JIT credential broker & policy-enforced execution wrapper for AWS, GCP, Terraform, Docker, and Git.
# Supports 3 modern role tiers:
#   - reader : read-only inspection, terraform plan, local docker build
#   - writer : non-IAM deployments, terraform apply (plan file), docker push, git push
#   - admin  : elevated operations when IAM/project-level changes are explicitly required
# Never writes cloud credentials to disk; injects short-lived tokens only into the child subshell.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
if [[ "$SCRIPT_DIR" == *"/.gemini/config/scripts" ]]; then
  REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
else
  REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
fi

usage() {
  cat >&2 <<'EOF'
Usage:
  ./scripts/cloud-exec.sh --env <sandbox|dev> --role <reader|writer|admin> --reason "<why>" [--dry-run] -- <command...>

Examples:
  ./scripts/cloud-exec.sh --env sandbox --role reader --reason "Preview infra" -- terraform plan -out=tfplan
  ./scripts/cloud-exec.sh --env sandbox --role writer --reason "Apply plan" -- terraform apply tfplan
  ./scripts/cloud-exec.sh --env sandbox --role admin  --reason "Apply IAM bindings" -- terraform apply tfplan
  ./scripts/cloud-exec.sh --env sandbox --role reader --reason "Inspect logs" -- gcloud run services list
EOF
  exit 2
}

die() {
  echo "cloud-exec.sh DENIED: $*" >&2
  exit 1
}

# Defense in depth: block parallel workers even if PreToolUse was bypassed
if [ "${AGY_AGENT_ROLE:-lead}" = "worker" ]; then
  die "AGY_AGENT_ROLE=worker cannot invoke cloud-exec.sh."
fi

ENV_NAME=""
ROLE_NAME=""
REASON=""
DRY_RUN=0

while [ $# -gt 0 ]; do
  case "$1" in
    --env)
      [ $# -ge 2 ] || usage
      ENV_NAME="$2"
      shift 2
      ;;
    --role)
      [ $# -ge 2 ] || usage
      ROLE_NAME="$2"
      shift 2
      ;;
    --reason)
      [ $# -ge 2 ] || usage
      REASON="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --)
      shift
      break
      ;;
    -h|--help)
      usage
      ;;
    *)
      die "Unknown option: $1"
      ;;
  esac
done

[ -n "$ENV_NAME" ] || die "--env is required"
[ -n "$ROLE_NAME" ] || die "--role is required"
[ -n "$REASON" ] || die "--reason is required"
[ $# -ge 1 ] || die "Command after -- is required"

# Hard-block production environments regardless of policy file
if grep -Eiq '^(prod|production|prd)($|[-_])' <<<"$ENV_NAME"; then
  die "Production environment '$ENV_NAME' is permanently blocked for AI agents."
fi

case "$ROLE_NAME" in
  reader|writer|admin) ;;
  *) die "Invalid --role '$ROLE_NAME'. Allowed: reader, writer, admin." ;;
esac

if [ -n "${AGY_CLOUD_POLICY_FILE:-}" ]; then
  POLICY_FILE="$AGY_CLOUD_POLICY_FILE"
elif [ -f "$REPO_ROOT/.agy-local/cloud-policy.json" ]; then
  POLICY_FILE="$REPO_ROOT/.agy-local/cloud-policy.json"
else
  POLICY_FILE="$REPO_ROOT/.agents/cloud-policy.json"
fi
[ -f "$POLICY_FILE" ] || die "Cloud policy file not found: $POLICY_FILE (set up .agy-local/cloud-policy.json or .agents/cloud-policy.json)"
jq empty "$POLICY_FILE" >/dev/null 2>&1 || die "Invalid JSON in policy file: $POLICY_FILE"

if ! jq -e --arg e "$ENV_NAME" '.allowedEnvs | index($e) != null' "$POLICY_FILE" >/dev/null; then
  die "Environment '$ENV_NAME' is not in allowedEnvs of $POLICY_FILE"
fi

TTL_SECONDS=$(jq -r '.ttlSeconds // 900' "$POLICY_FILE")
if ! [[ "$TTL_SECONDS" =~ ^[0-9]+$ ]] || [ "$TTL_SECONDS" -lt 900 ] || [ "$TTL_SECONDS" -gt 3600 ]; then
  TTL_SECONDS=900
fi

AWS_ROLE_ARN=$(jq -r --arg e "$ENV_NAME" --arg r "$ROLE_NAME" '.aws.roles[$e][$r] // empty' "$POLICY_FILE")
AWS_REGION_VAL=$(jq -r '.aws.region // "ap-northeast-1"' "$POLICY_FILE")
GCP_PROJECT_VAL=$(jq -r --arg e "$ENV_NAME" '.gcp.projects[$e] // empty' "$POLICY_FILE")
GCP_SA_EMAIL=$(jq -r --arg e "$ENV_NAME" --arg r "$ROLE_NAME" '.gcp.serviceAccounts[$e][$r] // empty' "$POLICY_FILE")

TOOL_RAW="$1"
TOOL_BASE=$(basename "$TOOL_RAW")
shift
CMD_ARGS=("$@")
CMD_STR="${TOOL_BASE} ${CMD_ARGS[*]:-}"

is_mutating_role() {
  [ "$ROLE_NAME" = "writer" ] || [ "$ROLE_NAME" = "admin" ]
}

validate_aws() {
  [ -n "$AWS_ROLE_ARN" ] || die "No AWS role configured for env='$ENV_NAME' role='$ROLE_NAME' in $POLICY_FILE"

  local sub1="${CMD_ARGS[0]:-}"
  local sub2="${CMD_ARGS[1]:-}"

  # Organization/account/audit tampering is always blocked regardless of role
  if grep -Eiq '^(organizations|account)([[:space:]]|$)' <<<"${sub1} ${sub2}"; then
    die "AWS service '$sub1' is blocked for AI agents."
  fi
  if [ "$sub1" = "sts" ] && [ "$sub2" = "assume-role" ]; then
    die "Nested sts assume-role is blocked."
  fi
  if grep -Eiq '(delete-trail|stop-logging|schedule-key-deletion|delete-secret)' <<<"$CMD_STR"; then
    die "Destructive AWS security/audit action is blocked."
  fi

  # IAM / KMS require explicit admin role
  if [ "$ROLE_NAME" != "admin" ] && grep -Eiq '^(iam|kms)([[:space:]]|$)' <<<"${sub1} ${sub2}"; then
    die "AWS service '$sub1' requires --role admin (blocked under '$ROLE_NAME')."
  fi

  if [ "$ROLE_NAME" = "reader" ]; then
    if ! grep -Eiq '^(sts get-caller-identity|s3 ls|logs (describe|get|filter-log-events|tail)|[a-z0-9-]+ (describe-|list-|get-))' <<<"${CMD_ARGS[*]:-}"; then
      die "Command not permitted under AWS 'reader' role: $CMD_STR"
    fi
  fi
}

validate_gcloud() {
  [ -n "$GCP_PROJECT_VAL" ] || die "No GCP project configured for env '$ENV_NAME' in $POLICY_FILE"
  [ -n "$GCP_SA_EMAIL" ] || die "No GCP service account configured for env='$ENV_NAME' role='$ROLE_NAME' in $POLICY_FILE"

  # Reject explicit mismatched --project
  local arg next_is_proj=0
  for arg in "${CMD_ARGS[@]}"; do
    if [ "$next_is_proj" -eq 1 ]; then
      [ "$arg" = "$GCP_PROJECT_VAL" ] || die "Cross-project access denied: '$arg' != '$GCP_PROJECT_VAL'"
      next_is_proj=0
    elif [ "$arg" = "--project" ]; then
      next_is_proj=1
    elif [[ "$arg" == --project=* ]]; then
      local val="${arg#--project=}"
      [ "$val" = "$GCP_PROJECT_VAL" ] || die "Cross-project access denied: '$val' != '$GCP_PROJECT_VAL'"
    fi
  done

  # Always block auth manipulation, orgs, billing, and project deletion
  if grep -Eiq '^(auth|organizations|billing)([[:space:]]|$)|projects[[:space:]]+delete|iam[[:space:]]+service-accounts[[:space:]]+keys[[:space:]]+create' <<<"${CMD_ARGS[*]:-}"; then
    die "Sensitive gcloud auth/org/billing/project-delete/SA-key command is blocked."
  fi

  # IAM / set-iam-policy / add-iam-policy-binding require admin
  if [ "$ROLE_NAME" != "admin" ] && grep -Eiq '(^iam([[:space:]]|$)|set-iam-policy|add-iam-policy-binding|remove-iam-policy-binding)' <<<"${CMD_ARGS[*]:-}"; then
    die "GCP IAM modification requires --role admin (blocked under '$ROLE_NAME')."
  fi

  if [ "$ROLE_NAME" = "reader" ]; then
    if ! grep -Eiq '(^|[[:space:]])(list|describe|get|get-iam-policy|read|tail|logs)([[:space:]]|$)' <<<"${CMD_ARGS[*]:-}"; then
      die "Command not permitted under GCP 'reader' role: $CMD_STR"
    fi
  fi
}

validate_terraform() {
  if ! jq -e --arg e "$ENV_NAME" '.terraform.allowedEnvs | index($e) != null' "$POLICY_FILE" >/dev/null; then
    die "Terraform is not permitted for env '$ENV_NAME' in $POLICY_FILE"
  fi
  if [ -z "$AWS_ROLE_ARN" ] && [ -z "$GCP_SA_EMAIL" ]; then
    die "Neither AWS role nor GCP SA is configured for env='$ENV_NAME' role='$ROLE_NAME'"
  fi

  local sub="" sub_idx=0 i
  for ((i=0; i<${#CMD_ARGS[@]}; i++)); do
    local a="${CMD_ARGS[$i]}"
    if [[ "$a" == -chdir=* ]]; then
      continue
    elif [ "$a" = "-chdir" ]; then
      i=$((i + 1))
      continue
    fi
    sub="$a"
    sub_idx="$i"
    break
  done
  local arg
  for arg in "${CMD_ARGS[@]}"; do
    if [ "$arg" = "-auto-approve" ] || [[ "$arg" == -auto-approve=* ]]; then
      die "terraform -auto-approve is forbidden."
    fi
  done

  case "$sub" in
    fmt|validate|version|init|plan|show|output|providers)
      ;;
    state)
      local sub2="${CMD_ARGS[$((sub_idx + 1))]:-}"
      case "$sub2" in
        list|show) ;;
        *) die "terraform state '$sub2' is blocked." ;;
      esac
      ;;
    apply)
      is_mutating_role || die "terraform apply requires --role writer (or --role admin when IAM changes are included)."
      if ! jq -e --arg e "$ENV_NAME" '.terraform.applyAllowedEnvs | index($e) != null' "$POLICY_FILE" >/dev/null; then
        die "terraform apply is not allowed for env '$ENV_NAME' in $POLICY_FILE"
      fi
      local has_plan_file=0 i
      for ((i=sub_idx+1; i<${#CMD_ARGS[@]}; i++)); do
        if [[ "${CMD_ARGS[$i]}" != -* ]]; then
          has_plan_file=1
          break
        fi
      done
      [ "$has_plan_file" -eq 1 ] || die "terraform apply requires a pre-generated plan file (e.g. terraform apply tfplan)."
      ;;
    destroy|import|taint|untaint|force-unlock)
      die "terraform '$sub' is blocked for AI agents."
      ;;
    *)
      die "Unsupported terraform subcommand '$sub'."
      ;;
  esac
}

validate_docker() {
  local sub="${CMD_ARGS[0]:-}"
  local arg prev=""
  for arg in "${CMD_ARGS[@]}"; do
    case "$arg" in
      --privileged|--pid=host|--network=host|--net=host|--ipc=host|--cap-add=ALL|--cap-add=SYS_ADMIN)
        die "Dangerous docker flag blocked: $arg"
        ;;
    esac
    if [ "$prev" = "-v" ] || [ "$prev" = "--volume" ] || [ "$prev" = "--mount" ] ||
       [[ "$arg" == -v* ]] || [[ "$arg" == --volume=* ]] || [[ "$arg" == --mount=* ]]; then
      if grep -Eiq '(docker\.sock|/\.aws|/\.config/gcloud|/\.ssh|\.git-credentials|:/host|source=/([^a-zA-Z0-9._-]|$)|^/:)' <<<"$arg"; then
        die "Dangerous docker volume/mount blocked: $arg"
      fi
    fi
    prev="$arg"
  done

  if [ "$sub" = "push" ]; then
    is_mutating_role || die "docker push requires --role writer (or admin)."
    local target_img="${CMD_ARGS[-1]:-}"
    if ! jq -e --arg img "$target_img" '
      (.docker.allowedRegistries // []) | any(. as $p | ($img | startswith($p)))
    ' "$POLICY_FILE" >/dev/null; then
      die "docker push target '$target_img' does not match docker.allowedRegistries in $POLICY_FILE"
    fi
  fi
}

validate_git() {
  local sub="${CMD_ARGS[0]:-}"
  case "$sub" in
    status|diff|log|fetch|pull)
      ;;
    push)
      is_mutating_role || die "git push requires --role writer (or admin)."
      local arg
      for arg in "${CMD_ARGS[@]}"; do
        case "$arg" in
          -f|--force|--force-with-lease*|--delete)
            die "Force/delete git push flags are blocked: $arg"
            ;;
          main|master|prod|production|*:main|*:master|*:prod|*:production|+*)
            die "Direct push to protected branch or force refspec blocked: $arg"
            ;;
        esac
      done
      local cur_branch
      cur_branch=$(git -C "$REPO_ROOT" symbolic-ref --short HEAD 2>/dev/null || echo "")
      case "$cur_branch" in
        main|master|prod|production)
          die "Cannot git push while checked out on protected branch '$cur_branch'."
          ;;
      esac
      ;;
    *)
      die "git '$sub' is not permitted via cloud-exec.sh."
      ;;
  esac
}

case "$TOOL_BASE" in
  aws) validate_aws ;;
  gcloud) validate_gcloud ;;
  terraform|tofu) validate_terraform ;;
  docker|docker-compose) validate_docker ;;
  git) validate_git ;;
  *) die "Tool '$TOOL_BASE' is not allowlisted in cloud-exec.sh." ;;
esac

write_audit_log() {
  local rc="$1"
  local log_dir
  if [ -d "$REPO_ROOT/.agy-local" ]; then
    log_dir="$REPO_ROOT/.agy-local/logs"
  else
    log_dir="$REPO_ROOT/.agents/logs"
  fi
  mkdir -p "$log_dir"
  jq -cn \
    --arg ts "$(date -Iseconds)" \
    --arg user "${USER:-unknown}" \
    --arg env "$ENV_NAME" \
    --arg role "$ROLE_NAME" \
    --arg reason "$REASON" \
    --arg tool "$TOOL_BASE" \
    --arg cmd "$CMD_STR" \
    --argjson dryRun "$DRY_RUN" \
    --argjson exitCode "$rc" \
    '{timestamp:$ts, user:$user, env:$env, role:$role, reason:$reason, tool:$tool, command:$cmd, dryRun:$dryRun, exitCode:$exitCode}' \
    >> "$log_dir/cloud-audit.jsonl"
}

if [ "$DRY_RUN" -eq 1 ]; then
  echo "[DRY-RUN OK] env=$ENV_NAME role=$ROLE_NAME ttl=${TTL_SECONDS}s cmd=$CMD_STR"
  write_audit_log 0
  exit 0
fi

# Live JIT credential acquisition & subshell execution
rc=0
(
  set -euo pipefail

  acquire_aws_sts() {
    [ -n "$AWS_ROLE_ARN" ] || die "No AWS role ARN for env='$ENV_NAME' role='$ROLE_NAME'"
    local sid="agy-${USER:-op}-${ENV_NAME}"
    local creds
    creds=$(aws sts assume-role \
      --role-arn "$AWS_ROLE_ARN" \
      --role-session-name "agy-${ENV_NAME}-${ROLE_NAME}" \
      --duration-seconds "$TTL_SECONDS" \
      --source-identity "$sid" \
      --output json)
    export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
    AWS_ACCESS_KEY_ID=$(jq -r '.Credentials.AccessKeyId' <<<"$creds")
    AWS_SECRET_ACCESS_KEY=$(jq -r '.Credentials.SecretAccessKey' <<<"$creds")
    AWS_SESSION_TOKEN=$(jq -r '.Credentials.SessionToken' <<<"$creds")
    export AWS_REGION="$AWS_REGION_VAL" AWS_DEFAULT_REGION="$AWS_REGION_VAL"
  }

  acquire_gcp_token() {
    [ -n "$GCP_SA_EMAIL" ] || die "No GCP SA for env='$ENV_NAME' role='$ROLE_NAME'"
    local tok
    tok=$(gcloud auth print-access-token \
      --impersonate-service-account="$GCP_SA_EMAIL" \
      --lifetime="${TTL_SECONDS}")
    export CLOUDSDK_AUTH_ACCESS_TOKEN="$tok"
    export GOOGLE_OAUTH_ACCESS_TOKEN="$tok"
    if [ -n "$GCP_PROJECT_VAL" ]; then
      export CLOUDSDK_CORE_PROJECT="$GCP_PROJECT_VAL"
      export GOOGLE_CLOUD_PROJECT="$GCP_PROJECT_VAL"
    fi
  }

  case "$TOOL_BASE" in
    aws)
      acquire_aws_sts
      exec "$TOOL_RAW" "${CMD_ARGS[@]}"
      ;;
    gcloud)
      acquire_gcp_token
      exec "$TOOL_RAW" "${CMD_ARGS[@]}"
      ;;
    terraform|tofu)
      [ -n "$AWS_ROLE_ARN" ] && acquire_aws_sts
      [ -n "$GCP_SA_EMAIL" ] && acquire_gcp_token
      exec "$TOOL_RAW" "${CMD_ARGS[@]}"
      ;;
    docker|docker-compose)
      if [ "${CMD_ARGS[0]:-}" = "push" ]; then
        DOCKER_TMP_CFG=$(mktemp -d)
        trap 'rm -rf "$DOCKER_TMP_CFG"' EXIT
        export DOCKER_CONFIG="$DOCKER_TMP_CFG"
        local_img="${CMD_ARGS[-1]:-}"
        if [[ "$local_img" == *".dkr.ecr."* ]]; then
          acquire_aws_sts
          reg_host="${local_img%%/*}"
          aws ecr get-login-password --region "$AWS_REGION_VAL" | docker login --username AWS --password-stdin "$reg_host" >/dev/null
        elif [[ "$local_img" == *"-docker.pkg.dev/"* ]]; then
          acquire_gcp_token
          reg_host="${local_img%%/*}"
          printf '%s' "$CLOUDSDK_AUTH_ACCESS_TOKEN" | docker login --username oauth2accesstoken --password-stdin "https://${reg_host}" >/dev/null
        fi
      fi
      exec "$TOOL_RAW" "${CMD_ARGS[@]}"
      ;;
    git)
      exec "$TOOL_RAW" "${CMD_ARGS[@]}"
      ;;
  esac
) || rc=$?

write_audit_log "$rc"
exit "$rc"
