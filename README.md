# agy-env-setup

Antigravity CLI (`agy`) の **Terminal Sandbox** を活用し、以下の運用を安全に実現するためのテンプレート・フック・JIT（Just-In-Time）認証ブローカー・Terraform IAM モジュール集です。

1. **ローカル・ループエンジニアリング**: 認証情報ゼロ＆ネットワーク制限された Sandbox 内でコード修正・テスト・`terraform fmt/validate` を自律反復。
2. **`herdr` マルチエージェント並列運用**: プロジェクトリポジトリ直下の指示エージェント（`lead`）と、`git worktree` 分離された実装ワーカー（`worker`）を役割分離。
3. **オンデマンド JIT クラウド実行**: AWS / Google Cloud / Terraform (`plan`・`apply`) / Docker / Git (`push`) が必要なときだけ、人間の都度承認（`force_ask`）と短命トークン（STS AssumeRole / GCP SA Impersonation）で一時実行。

---

## パブリック公開時の秘密情報・顧客情報保護設計

本リポジトリはパブリック公開を前提としているため、**秘密情報および顧客固有識別子をリポジトリに含めない構造**になっています。

- 本リポジトリにある設定はすべて **汎用テンプレート**（`*.example.json`, `*.tfvars.example`）です。
- 顧客別のアカウント ID・プロジェクト ID・Terraform 変数・状態・実行監査ログ・作業メモは `.gitignore` で除外しています：
  - `cloud-policy.json`, `.agents/cloud-policy.json`, `local/`, `work/`
  - `*.tfvars`, `*.tfstate*`, `.terraform/`, `*.tfplan`, `tfplan`
  - `.env*`, `*.pem`, `*.key`, `*credentials*.json`
  - `.agents/logs/`, `.agents/loop/`, `*BLOCKED.md`
- GitHub Actions（[.github/workflows/security-check.yml](.github/workflows/security-check.yml)）と [.gitleaks.toml](.gitleaks.toml) により、シークレット混入・構文エラー・テスト失敗を自動検知します。

---

## ディレクトリ構成

```text
agy-env-setup/
├── config/
│   └── antigravity-cli.settings.example.json  # ~/.gemini/antigravity-cli/settings.json 用雛形
├── infra/terraform/
│   ├── aws/                                   # AI Agent 専用 IAM Role + Permission Boundary モジュール
│   ├── gcp/                                   # AI Agent 専用 Service Account モジュール (鍵レス Impersonation)
│   └── examples/gcp-project/                  # GCP プロジェクト別呼び出しルート構成の雛形
├── scripts/
│   ├── install-global.sh                      # ~/.gemini/config/ へ共通フック・スキル・ブローカーを一括配置
│   ├── install-cli-settings.sh                # ~/.gemini/antigravity-cli/settings.json への安全なマージ
│   ├── install-git-hooks.sh                   # コミット前シークレット検知 (.git/hooks/pre-commit) を導入
│   ├── init-repo-local.sh                     # .git/info/exclude + .agy-local/ のみ作成（リポ無汚染）
│   ├── init-repo.sh                           # プロジェクトリポジトリへ .agents/ と scripts/ を導入
│   ├── new-gcp-project-tf.sh                  # GCP プロジェクト別 Terraform ディレクトリ生成 (local/gcp/<id> 等)
│   ├── herdr-agent.sh                         # worktree 分離した lead / worker セッション起動
│   └── phase0-smoke.sh                        # ローカル環境チェック
├── templates/repo/                            # プロジェクトアプリリポジトリ / グローバル設定へ配布される実体
│   ├── AGENTS.md
│   ├── .agents/
│   │   ├── hooks.json
│   │   ├── cloud-policy.example.json
│   │   ├── hooks/ (session-init.sh, guard-tools.sh, redact-output.sh, loop-gate.sh)
│   │   └── skills/ (cloud-ops/SKILL.md, herdr-worker/SKILL.md)
│   └── scripts/ (cloud-exec.sh, verify.example.sh)
└── tests/
    ├── test-hooks.sh                          # PreToolUse / Stop / SessionStart フックの単体テスト
    └── test-cloud-exec.sh                     # JIT ブローカーのポリシー強制テスト
```

---

## クイックスタート

### 1. 環境確認
```bash
./scripts/phase0-smoke.sh
```

### 2. CLI グローバル設定の配置
```bash
./scripts/install-cli-settings.sh
```
既存の `trustedWorkspaces` 等を残したまま `~/.gemini/antigravity-cli/settings.json` へ設定を安全にマージします（バックアップ `.bak` も自動作成されます）。

### 3. プロジェクトアプリケーションリポジトリへの適用
プロジェクトリポジトリに Git 管理ファイルを追加しない **グローバル運用（推奨）** と、リポジトリ内で完結する **ローカル配布運用** の 2 通りを選べます。

#### 方法 A: グローバル運用（プロジェクトリポを汚さない・推奨）
```bash
# 1. マシン全体に1回だけインストール (~/.gemini/config/ と settings.json)
./scripts/install-global.sh

# 2. 各プロジェクトリポジトリで .git/info/exclude + .agy-local/ のみ作成
./scripts/init-repo-local.sh /path/to/clients/<customer>/<app-repo>
```

#### 方法 B: リポジトリ同梱運用（チームで .agents/ を共有したい場合）
```bash
./scripts/init-repo.sh /path/to/clients/<customer>/<app-repo>
```
それぞれの環境で `cloud-policy.json` に顧客の `sandbox` / `dev` アカウント・プロジェクト ID を設定してください（`prod` は恒久ブロック、公開リポにはコミットしないこと）。

### 4. `herdr` での起動
```bash
# 指示エージェント（1リポジトリ1本：JIT cloud-exec.sh 要求可）
/path/to/agy-env-setup/scripts/herdr-agent.sh lead /path/to/clients/<customer>/<app-repo>

# 並列ワーカー（worktree 分離：ローカルループ専任、クラウド実行禁止）
/path/to/agy-env-setup/scripts/herdr-agent.sh worker /path/to/clients/<customer>/<app-repo> feat-api main
```

---

## ライセンス

[MIT License](LICENSE)

