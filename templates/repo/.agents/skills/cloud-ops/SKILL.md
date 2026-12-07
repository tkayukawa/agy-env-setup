---
name: cloud-ops
description: Standard operating procedure for requesting and executing on-demand JIT cloud, Terraform (plan/apply), Docker, and Git remote operations via scripts/cloud-exec.sh.
---

# JIT Cloud & Infra Operations (`cloud-ops`)

Use this skill ONLY when local loop work is complete (or blocked on real cloud state) and you need temporary elevated access to AWS, Google Cloud, Terraform (`plan`/`apply`), Docker, or Git remote (`push`/`pull`).

## Pre-Conditions
1. You are the **lead agent** (not a `worker` session in a `herdr` parallel fan-out).
2. For mutating operations (`--role deployer`: `terraform apply`, `docker push`, `git push`), local checks (`./scripts/verify.sh`, `terraform fmt -check`, `terraform validate`) MUST pass first. Read-only inspection (`--role readonly`) does not require running `verify.sh` beforehand.
3. For `terraform apply`, a human-reviewed plan file (`tfplan`) has already been generated with `--role readonly` and `terraform plan -out=tfplan`.

## Execution Procedure

1. **Choose the least-privileged role**:
   - Use `--role readonly` for: AWS/GCP log & resource inspection, `terraform init`, `terraform plan`, `terraform show`, `terraform state list`, `docker build`, `docker compose`.
   - Use `--role deployer` ONLY for: `terraform apply tfplan`, `docker push`, or explicit `dev` deployment commands.
2. **Verify target environment** against `.agents/cloud-policy.json` (`dev` or `stg`; `prod` is never permitted for AI agents).
3. **Invoke via `scripts/cloud-exec.sh`** (never chain commands with `;`, `&&`, `||`, `|`, or `$(...)`):

```bash
# Terraform plan (readonly JIT role)
./scripts/cloud-exec.sh --env dev --role readonly --reason "Preview infra diff for feature X" -- terraform plan -out=tfplan

# Terraform apply from reviewed plan (deployer JIT role)
./scripts/cloud-exec.sh --env dev --role deployer --reason "Apply reviewed tfplan to dev" -- terraform apply tfplan

# AWS / GCP inspection (readonly JIT role)
./scripts/cloud-exec.sh --env dev --role readonly --reason "Check recent Cloud Run / ECS service logs" -- gcloud run services list
./scripts/cloud-exec.sh --env dev --role readonly --reason "Check ECS service status" -- aws ecs list-clusters

# Docker build / test (safe wrapper)
./scripts/cloud-exec.sh --env dev --role readonly --reason "Build app container image" -- docker build -t app:dev .

# Git push feature branch
./scripts/cloud-exec.sh --env dev --role deployer --reason "Push verified feature branch" -- git push -u origin feature/my-branch
```

4. **Wait for human approval**: `PreToolUse` enforces `force_ask` on every `cloud-exec.sh` call. Explain clearly what will run and why.
5. **Never print or store credentials**: Do not inspect environment variables or tokens inside `cloud-exec.sh`.
