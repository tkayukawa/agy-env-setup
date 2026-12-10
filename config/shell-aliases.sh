# Shell helper function for Antigravity CLI (agy) with lead / worker shortcuts.
# Source this file from ~/.bashrc or ~/.zshrc:
#   source ~/code/work/agy-env-setup/config/shell-aliases.sh

agy() {
  local kit_dir="${AGY_ENV_SETUP_DIR:-$HOME/code/work/agy-env-setup}"
  case "${1:-}" in
    lead)
      shift
      "$kit_dir/scripts/herdr-agent.sh" lead "$PWD" "$@"
      ;;
    worker)
      shift
      if [ $# -lt 1 ]; then
        echo "Usage: agy worker <task-id> [base-ref]" >&2
        return 2
      fi
      "$kit_dir/scripts/herdr-agent.sh" worker "$PWD" "$@"
      ;;
    *)
      command agy "$@"
      ;;
  esac
}
