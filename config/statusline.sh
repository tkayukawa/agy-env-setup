#!/usr/bin/env bash
# Custom statusLine script for Antigravity CLI (agy).
# Reads session telemetry JSON from stdin and renders:
#   Model | effort: <level> | Context: <pct>%(<current>/<window>) | total: <session_tokens> | mode: <mode>
set -euo pipefail

input=$(cat)

format_tokens() {
  local n="${1:-}"
  local zero_as_dash="${2:-0}"
  if [ -z "$n" ] || [ "$n" = "null" ] || ! [[ "$n" =~ ^[0-9]+$ ]]; then
    echo "--"
    return
  fi
  if [ "$zero_as_dash" -eq 1 ] && [ "$n" -eq 0 ]; then
    echo "--"
    return
  fi
  if [ "$n" -ge 1000000 ]; then
    awk -v v="$n" 'BEGIN { printf "%.1fM", v/1000000 }'
  elif [ "$n" -ge 1000 ]; then
    awk -v v="$n" 'BEGIN { printf "%.1fk", v/1000 }'
  else
    echo "$n"
  fi
}

model=$(jq -r '.model.display_name // .model.id // "-"' <<<"$input")
effort=$(jq -r '.model.effort // "-"' <<<"$input")
[ -z "$effort" ] && effort="-"

mode=$(jq -r '.cycle_mode // ""' <<<"$input")
[ -z "$mode" ] && mode="default"

used_pct_raw=$(jq -r '.context_window.used_percentage // empty' <<<"$input")
if [ -n "$used_pct_raw" ] && [ "$used_pct_raw" != "null" ]; then
  used_pct=$(awk -v p="$used_pct_raw" 'BEGIN { printf "%.1f%%", p }')
else
  used_pct="--%"
fi

cur_usage=$(jq -r '.context_window.current_usage // empty' <<<"$input")
cur_fmt=$(format_tokens "$cur_usage" 1)

win_size=$(jq -r '.context_window.context_window_size // empty' <<<"$input")
win_fmt=$(format_tokens "$win_size" 1)

in_tok=$(jq -r '.context_window.total_input_tokens // 0' <<<"$input")
out_tok=$(jq -r '.context_window.total_output_tokens // 0' <<<"$input")
if [[ "$in_tok" =~ ^[0-9]+$ ]] && [[ "$out_tok" =~ ^[0-9]+$ ]]; then
  sess_tot=$((in_tok + out_tok))
  sess_fmt=$(format_tokens "$sess_tot" 0)
else
  sess_fmt="--"
fi

printf "%s | effort: %s | Context: %s(%s/%s) | total: %s | mode: %s\n" \
  "$model" "$effort" "$used_pct" "$cur_fmt" "$win_fmt" "$sess_fmt" "$mode"
