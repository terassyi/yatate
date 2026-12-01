#!/bin/bash
# Claude Code status line: model, a bar of context window usage, and token counts.
#   Opus 5.5 | [████████░░░░░░░░░░░░] 42% 84k/200k | out 1.2k
# The bar is green below 60%, yellow below 80%, and red from 80%.
# Input is the status line JSON that Claude Code writes to stdin.
set -euo pipefail

IFS='|' read -r model pct used size out < <(jq -r '
  def short: if . < 1000 then tostring
             elif . < 10000 then ((. / 100 | round) / 10 | tostring) + "k"
             else ((. / 1000 | round) | tostring) + "k" end;
  [ (.model.display_name // "?"),
    ((.context_window.used_percentage // 0) | round),
    ((.context_window.total_input_tokens // 0) | short),
    ((.context_window.context_window_size // 0) | short),
    ((.context_window.total_output_tokens // 0) | short) ] | join("|")')

if [ "$pct" -gt 100 ]; then
  pct=100
fi

width=20
filled=$((pct * width / 100))
bar=""
for ((i = 0; i < width; i++)); do
  if [ "$i" -lt "$filled" ]; then bar+="█"; else bar+="░"; fi
done

if [ "$pct" -ge 80 ]; then
  color=31
elif [ "$pct" -ge 60 ]; then
  color=33
else
  color=32
fi

printf '%s | \033[%sm[%s] %s%%\033[0m %s/%s | out %s' "$model" "$color" "$bar" "$pct" "$used" "$size" "$out"
