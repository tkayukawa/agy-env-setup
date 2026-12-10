---
name: cloud-ops
description: Standard operating procedure for requesting and executing on-demand JIT cloud, Terraform (plan/apply), Docker, and Git remote operations via scripts/cloud-exec.sh using reader, writer, or admin roles across sandbox/dev environments.
---

# JIT Cloud & Infra Operations (`cloud-ops`)

Use this skill ONLY when local loop work is complete (or blocked on real cloud state) and you need temporary elevated access to AWS, Google Cloud, Terraform (`plan`/`apply`), Docker, or Git remote (`push`/`pull`).

## Pre-Conditions
1. You are the **lead agent** (not a `worker` session in a `herdr` parallel fan-out).
2. For mutating operations (`--role writer` or `--role admin`: `terraform apply`, `docker push`, `git push`), local checks (`./scripts/verify.sh`, `terraform fmt -check`, `terraform validate`) MUST pass first. Read-only inspection (`--role reader`) does not require running `verify.sh` beforehand.
3. For `terraform apply`, a human-reviewed plan file (`tfplan`) has already been generated with `--role reader` and `terraform plan -out=tfplan`.

## Execution Procedure

1. **Choose the least-privileged role (`reader` < `writer` < `admin`)**:
   - `--role reader`: AWS/GCP log & resource inspection, `terraform init`, `terraform plan`, `terraform show`, `terraform state list`, `docker build`, `docker compose`.
   - `--role writer`: Non-IAM `terraform apply tfplan`, `docker push`, `git push`, or standard `sandbox` / `dev` service deployments.
   - `--role admin`: Use ONLY when IAM policy bindings, service account creation, or project-level admin operations are strictly required and permitted in `.agents/cloud-policy.json`.
2. **Verify target environment** against `.agy-local/cloud-policy.json` (or `.agents/cloud-policy.json`) (`sandbox` or `dev`; **`prod` is permanently blocked for AI agents**).
3. **Invoke via `cloud-exec.sh`** (`~/.gemini/config/scripts/cloud-exec.sh` if globally installed, or `./scripts/cloud-exec.sh` if repo-local; never chain commands with `;`, `&&`, `||`, `|`, or `$(...)`). Pass `BypassSandbox: true` when calling `run_command`, as `cloud-exec.sh` needs host credentials/network and `PreToolUse` enforces `force_ask` for human approval:

```bash
# Terraform plan (reader JIT role)
./scripts/cloud-exec.sh --env sandbox --role reader --reason "Preview infra diff for feature X" -- terraform plan -out=tfplan

# Terraform apply without IAM changes (writer JIT role)
./scripts/cloud-exec.sh --env sandbox --role writer --reason "Apply reviewed tfplan to sandbox" -- terraform apply tfplan

# Terraform apply including IAM bindings (admin JIT role)
./scripts/cloud-exec.sh --env sandbox --role admin --reason "Apply reviewed tfplan including Cloud Run IAM binding" -- terraform apply tfplan

# AWS / GCP inspection (reader JIT role)
./scripts/cloud-exec.sh --env sandbox --role reader --reason "Check recent Cloud Run services" -- gcloud run services list
./scripts/cloud-exec.sh --env sandbox --role reader --reason "Check ECS service status" -- aws ecs list-clusters

# Docker build / test (safe wrapper)
./scripts/cloud-exec.sh --env sandbox --role reader --reason "Build app container image" -- docker build -t app:sandbox .

# Git push feature branch (writer JIT role)
./scripts/cloud-exec.sh --env sandbox --role writer --reason "Push verified feature branch" -- git push -u origin feature/my-branch
```

4. **Wait for human approval**: `PreToolUse` enforces `force_ask` on every `cloud-exec.sh` call. Explain clearly what will run and why.
5. **Never print or store credentials**: Do not inspect environment variables or tokens inside `cloud-exec.sh`.
