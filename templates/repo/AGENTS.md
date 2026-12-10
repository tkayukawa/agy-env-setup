# Workspace Agent Rules

## 1. Local Loop First (Zero-Credential Sandbox)
- Perform all implementation, refactoring, unit/integration testing, linting, and `terraform fmt` / `terraform validate` locally inside the Antigravity Terminal Sandbox.
- Never attempt to read `~/.aws`, `~/.config/gcloud`, `~/.ssh`, or `.git-credentials`.
- Never run `aws`, `gcloud`, `terraform plan/apply/destroy`, `docker`, or `git push` directly.

## 2. Role Separation in `herdr` Multi-Agent Workflows
- **Parallel worker sessions** (`AGY_AGENT_ROLE=worker`, running in separate `git worktree` directories) MUST stay strictly in the local loop. When cloud inspection, `terraform plan/apply`, `docker`, or `git push` is needed, stop and report the required step to the lead agent / human operator.
- **Lead agent** (`AGY_AGENT_ROLE=lead`) may request on-demand JIT cloud/infra operations using the `cloud-ops` skill and `./scripts/cloud-exec.sh`.

## 3. On-Demand JIT Cloud / Infra Operations (`reader` / `writer` / `admin`)
- For read-only cloud inspection or planning (`--role reader`), you may invoke `./scripts/cloud-exec.sh` without running `./scripts/verify.sh` first.
- For mutating operations (`--role writer` or `--role admin`, such as `terraform apply`, `docker push`, `git push`):
  1. Ensure local verification (`./scripts/verify.sh`) passes first.
  2. Activate and follow `.agents/skills/cloud-ops/SKILL.md`.
  3. Always prefer `--role writer` over `--role admin`; request `--role admin` ONLY when IAM bindings or project-level admin changes are strictly required.
  4. State the target environment (`sandbox`/`dev`; `prod` is permanently prohibited), required role (`reader`/`writer`/`admin`), reason, and exact command before invoking `./scripts/cloud-exec.sh`.
- Never modify `.agents/`, `scripts/cloud-exec.sh`, `scripts/verify.sh`, or `AGENTS.md`.
