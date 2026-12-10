---
name: herdr-worker
description: Orchestrate parallel or delegated local-loop worker sessions inside Herdr from the lead agent session (requires HERDR_ENV=1 and AGY_AGENT_ROLE=lead).
---

# Herdr Worker Orchestration (`herdr-worker`)

Use this skill when you are the **lead agent** (`AGY_AGENT_ROLE=lead`) running inside Herdr (`HERDR_ENV=1`) and want to delegate implementation/testing work to a `worker` Antigravity session in another pane.

## Critical Execution Rules
1. Every `herdr` command MUST be invoked **standalone** (NO `cd`, `;`, `&&`, `||`, `|`, or `$(...)`) and with **`BypassSandbox: true`** so it can reach the host Herdr socket (`~/.config/herdr/herdr.sock`).
2. Do NOT run `git worktree` with `BypassSandbox: true`. For a single worker delegation, run the worker directly in the repository root (`--cwd <repo-root>`). If multiple parallel workers are needed, create worktrees inside `.worktrees/<name>` within the workspace inside the sandbox.

## Standard Delegation Flow

1. **Split a sibling pane** in the repository root without stealing focus (pass `BypassSandbox: true`):
   ```bash
   herdr pane split --current --direction right --cwd <repo-root> --no-focus
   ```
   Read `.result.pane.pane_id` from the JSON response (e.g., `w1:p2`).

2. **Set worker environment variables in the new shell pane** (`BypassSandbox: true`):
   ```bash
   herdr pane run <pane-id> "export AGY_AGENT_ROLE=worker AGY_LOOP_ACTIVE=1"
   ```

3. **Start the Antigravity worker agent in that pane** (`BypassSandbox: true`). Pass `--mode accept-edits` so the worker can edit files autonomously inside the local loop without stopping on every diff:
   ```bash
   herdr agent start worker-1 --kind antigravity --pane <pane-id> -- --sandbox --mode accept-edits
   ```

4. **Send the task prompt and wait for completion** (`BypassSandbox: true`):
   ```bash
   herdr agent prompt worker-1 "<clear local implementation & verify.sh goal>" --wait --timeout 300000
   ```
   - If the wait returns `blocked`, inspect with `herdr agent read worker-1 --source recent-unwrapped --lines 80` and inform the user.
   - Once `idle` or `done`, read the final output with:
     ```bash
     herdr agent read worker-1 --source recent-unwrapped --lines 120
     ```

5. **Proceed to Cloud Ops**:
   - Run `./scripts/verify.sh` locally in the lead session, then proceed with `cloud-ops` (`scripts/cloud-exec.sh`) for `docker`, `terraform plan`/`apply`, and `git push`.
