#!/bin/bash
# Statusline do Claude Code: guarda os limites de uso para o Baseline ler.
# Se você já tem uma statusline, passe o comando dela como argumento:
#   claude-usage.sh meu-comando
entrada=$(cat)
pasta="$HOME/Library/Application Support/Baseline"
mkdir -p "$pasta"
novo=$(printf '%s' "$entrada" | jq -c 'select(.rate_limits != null) | {saved: now, rate_limits: (.rate_limits | {five_hour, seven_day})}' 2>/dev/null)
if [ -n "$novo" ]; then
  tmp=$(mktemp "$pasta/claude.XXXXXX") && printf '%s' "$novo" > "$tmp" && mv -f "$tmp" "$pasta/claude.json"
fi
if [ $# -gt 0 ]; then
  printf '%s' "$entrada" | "$@"
else
  printf '%s' "$entrada" | jq -r '[.model.display_name, (.rate_limits.five_hour.used_percentage // empty | "sessão \(round)%"), (.rate_limits.seven_day.used_percentage // empty | "semana \(round)%")] | join(" · ")'
fi
