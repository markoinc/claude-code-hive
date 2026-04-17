#!/bin/bash
# Hive — Status check
# Prints per-instance runtime state: up/down, claude pid, bun pid,
# open Discord connections, and bun process age (for rotation decisions).

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/hive-config.sh"

RUNNING="$("$TMUX_BIN" list-sessions -F '#{session_name}' 2>/dev/null || true)"

printf "%-20s %-7s %s\n" "INSTANCE" "STATE" "DETAIL"
printf "%-20s %-7s %s\n" "--------" "-----" "------"

UP=0
DOWN=0
while IFS= read -r line; do
  [ -z "$line" ] && continue
  parse_line "$line"
  if echo "$RUNNING" | grep -q "^${instance}$"; then
    state="$(session_state "$instance")"
    printf "%-20s %-7s %s\n" "$instance" "UP" "$state"
    UP=$((UP + 1))
  else
    printf "%-20s %-7s %s\n" "$instance" "DOWN" "bot=$bot_label  config=$config_dir"
    DOWN=$((DOWN + 1))
  fi
done <<< "$HIVE"

TOTAL=$((UP + DOWN))
echo
echo "$UP/$TOTAL instances running  ($DOWN down)"
