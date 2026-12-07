# Repository Rules (`agy-env-setup`)

This repository is intended to be published publicly at `https://github.com/tkayukawa/agy-env-setup`.

## Mandatory Rules
1. **No Secrets or Customer Data**: Never commit real AWS Account IDs, GCP Project IDs, IAM ARNs, operator emails, tokens, `.tfvars`, `.tfstate`, or `cloud-policy.json`. Use sanitized placeholders (`123456789012`, `example-client-dev`) in examples and tests.
2. **Maintain Build Log & Blog Draft**: Whenever architecture, design decisions, hooks/scripts, or Phase 0–4 verification results change, update `docs/architecture-and-build-log.md` with sanitized details so the overall picture and implementation process remain up to date.
3. **Run Tests After Edits**: After modifying files under `.agents/`, `templates/`, `scripts/`, or `infra/`, run:
   - `./tests/test-hooks.sh`
   - `./tests/test-cloud-exec.sh`
   - `terraform fmt -check -recursive infra/terraform`
