#!/usr/bin/env bash
# PreToolUse hook for Antigravity CLI (matcher: run_command|write_file|edit_file).
# Enforces local-loop sandbox isolation and gates JIT cloud operations behind force_ask.
set -euo pipefail

input=$(cat)
tool_name=$(jq -r '.toolCall.name // ""' <<<"$input")

deny() {
  jq -n --arg r "$1" '{decision: "deny", reason: $r}'
  exit 0
}

force_ask() {
  jq -n --arg r "$1" '{decision: "force_ask", reason: $r}'
  exit 0
}

pass_through() {
  # PreToolUse requires an explicit "decision" field ("allow", "deny", "ask", "force_ask").
  # Returning {} causes agy to deny the tool call with an empty reason.
  # Safe local sandbox commands and non-protected file edits default to "allow"
  # (set AGY_HOOK_PASS_DECISION=ask if you want interactive confirmation).
  local d="${AGY_HOOK_PASS_DECISION:-allow}"
  jq -cn --arg d "$d" '{decision: $d}'
  exit 0
}

case "$tool_name" in
  write_file|edit_file)
    target=$(jq -r '
      .toolCall.args.Path //
      .toolCall.args.TargetFile //
      .toolCall.args.path //
      .toolCall.args.file_path // ""
    ' <<<"$input")

    if grep -Eq '(^|/)\.agents(/|$)|(^|/)\.agy-local(/|$)|(^|/)scripts/(cloud-exec|verify)\.sh$|(^|/)AGENTS\.md$' <<<"$target"; then
      deny "Protected governance/hook file cannot be modified by the agent: $target"
    fi
    if grep -Eq '(^|/)(\.aws|\.ssh|\.git-credentials|\.config/gcloud)(/|$)' <<<"$target"; then
      deny "Writing to credential locations is forbidden: $target"
    fi
    pass_through
    ;;

  run_command)
    cmd=$(jq -r '.toolCall.args.CommandLine // ""' <<<"$input")
    bypass=$(jq -r '.toolCall.args.BypassSandbox // false' <<<"$input")

    # 1. Clean invocation of cloud-exec.sh (repo-local or global ~/.gemini/config/scripts/cloud-exec.sh)
    if grep -Eq '^[[:space:]]*((\./)?scripts/cloud-exec\.sh|(~|\$HOME|/home/[^/]+|/Users/[^/]+)/\.gemini/config/scripts/cloud-exec\.sh)([[:space:]]|$)' <<<"$cmd"; then
      # Reject multi-line or shell control operators so nothing can ride along unsandboxed
      if [ "$(wc -l <<<"$cmd")" -gt 1 ] || grep -Eq '(;|&&|\|\||\||`|\$\(|<\(|>\(|[><&])' <<<"$cmd"; then
        deny "Shell chaining, redirection, or substitution is forbidden with cloud-exec.sh."
      fi
      if [ "${AGY_AGENT_ROLE:-lead}" = "worker" ]; then
        deny "Parallel worker agents (AGY_AGENT_ROLE=worker) cannot execute cloud-exec.sh. Escalate to the lead agent."
      fi
      force_ask "JIT cloud/infra/remote execution via cloud-exec.sh requires explicit human approval."
    fi

    # 1b. Clean invocation of herdr CLI for lead orchestration (forbidden for workers)
    if grep -Eq '^[[:space:]]*herdr([[:space:]]|$)' <<<"$cmd"; then
      if [ "$(wc -l <<<"$cmd")" -gt 1 ] || grep -Eq '(;|&&|\|\||\||`|\$\(|<\(|>\(|[><&])' <<<"$cmd"; then
        deny "Shell chaining, redirection, or substitution is forbidden with herdr."
      fi
      if [ "${AGY_AGENT_ROLE:-lead}" = "worker" ]; then
        deny "Parallel worker agents (AGY_AGENT_ROLE=worker) cannot spawn or control herdr sessions."
      fi
      # Allow lead to orchestrate clean standalone herdr commands (including host socket access)
      pass_through
    fi

    # 2. All other commands MUST stay inside the sandbox
    if [ "$bypass" = "true" ]; then
      deny "BypassSandbox is forbidden outside approved scripts/cloud-exec.sh or standalone herdr invocations."
    fi

    # 3. Block credential path access in shell commands
    if grep -Eq '(~/\.aws|/\.aws(/|$)|~/\.config/gcloud|/\.config/gcloud(/|$)|~/\.ssh|/\.ssh(/|$)|\.git-credentials)' <<<"$cmd"; then
      deny "Accessing host credential directories is forbidden."
    fi

    # 4. Block direct cloud / infra CLIs at command boundaries
    lead='(^|[;&|(`"'"'"']|\$\()[[:space:]]*([[:alnum:]_]+=[^[:space:]]*[[:space:]]+)*'
    wrap='((sudo|env|npx|xargs|nohup|exec|command)[[:space:]]+|timeout[[:space:]]+[^[:space:]]+[[:space:]]+)*'
    cloud_tools='([^[:space:];&|]*/)?(aws|gcloud|gsutil|bq|pulumi|kubectl|helm|eksctl|sam|cdk|docker|docker-compose|podman)([[:space:]]|$)'
    if grep -Eq "${lead}${wrap}${cloud_tools}" <<<"$cmd"; then
      deny "Direct cloud/container CLI calls are blocked. Use scripts/cloud-exec.sh via the cloud-ops skill."
    fi

    # 5. Terraform/OpenTofu: allow only local-only fmt/validate/version/init -backend=false
    tf_cmd='([^[:space:];&|]*/)?(terraform|tofu)([[:space:]]|$)'
    if grep -Eq "${lead}${wrap}${tf_cmd}" <<<"$cmd"; then
      if ! grep -Eq '^[[:space:]]*(terraform|tofu)[[:space:]]+(fmt|validate|version|init[[:space:]]+-backend=false)([[:space:][:alnum:]_./=-]*)$' <<<"$cmd" ||
         grep -Eq '(;|&&|\|\||\||`|\$\()' <<<"$cmd"; then
        deny "Only local terraform fmt/validate/version/init -backend=false are allowed directly. Use scripts/cloud-exec.sh for plan/apply."
      fi
    fi

    # 6. Block remote git mutations & deploy shortcuts in local loop
    if grep -Eq "${lead}${wrap}([^[:space:];&|]*/)?git[[:space:]]+(push|remote[[:space:]]+(add|set-url))([[:space:]]|$)" <<<"$cmd"; then
      deny "Remote git mutations are blocked in local loop. Use scripts/cloud-exec.sh -- git push ..."
    fi
    if grep -Eiq '(make|npm|pnpm|yarn|task|just)[[:space:]][^;&|]*deploy|(^|[;&|][[:space:]]*)((ba)?sh[[:space:]]+)?[^[:space:]]*deploy[^[:space:]]*\.sh' <<<"$cmd"; then
      deny "Deploy wrapper commands are blocked in local loop."
    fi

    pass_through
    ;;

  *)
    pass_through
    ;;
esac
