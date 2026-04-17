#!/bin/bash
# rotate-instance.sh — Restart a single hive instance.
# Used by the watchdog for zombie recovery and for manual debugging.
#
# Usage: bash scripts/rotate-instance.sh <instance_name>

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/hive-config.sh"

TARGET="${1:-}"
[ -z "$TARGET" ] && { echo "Usage: rotate-instance.sh <instance_name>" >&2; exit 2; }

MATCH=""
while IFS= read -r line; do
  [ -z "$line" ] && continue
  parse_line "$line"
  if [ "$instance" = "$TARGET" ]; then
    MATCH="$line"
    break
  fi
done <<< "$HIVE"

if [ -z "$MATCH" ]; then
  echo "ERROR: $TARGET is not in the instance registry." >&2
  exit 1
fi

# Reuse start-hive.sh's filter to launch just this one.
unset TMUX 2>/dev/null || true
"$TMUX_BIN" kill-session -t "$TARGET" 2>/dev/null || true
sleep 2
bash "$SCRIPT_DIR/start-hive.sh" --only "$TARGET"
