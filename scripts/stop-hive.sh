#!/bin/bash
# Hive — Stop instances (all, by bot label, or specific names)
#
# Usage:
#   bash scripts/stop-hive.sh            # stop everything in the registry
#   bash scripts/stop-hive.sh a          # stop instances where bot_label=a
#   bash scripts/stop-hive.sh --only a-general,b-sales

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/hive-config.sh"

FILTER="${1:-all}"
ONLY=""
if [ "$FILTER" = "--only" ]; then
  ONLY="${2:-}"
fi

should_stop() {
  parse_line "$1"
  if [ -n "$ONLY" ]; then
    case ",$ONLY," in
      *",$instance,"*) return 0 ;;
      *) return 1 ;;
    esac
  fi
  [ "$FILTER" = "all" ] && return 0
  [ "$FILTER" = "$bot_label" ] && return 0
  return 1
}

STOPPED=0
while IFS= read -r line; do
  [ -z "$line" ] && continue
  if should_stop "$line"; then
    parse_line "$line"
    if "$TMUX_BIN" kill-session -t "$instance" 2>/dev/null; then
      echo "stopped $instance"
      STOPPED=$((STOPPED + 1))
    fi
  fi
done <<< "$HIVE"

echo
echo "Stopped $STOPPED instance(s). Remaining tmux sessions:"
"$TMUX_BIN" list-sessions 2>/dev/null || echo "(none)"
