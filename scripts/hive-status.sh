#!/bin/bash
# Hive — Status check
# Shows which instances are running and which are down

TMUX_BIN="/opt/homebrew/bin/tmux"
HIVE_DIR="${HIVE_DIR:-$HOME/hive}"

RUNNING=$($TMUX_BIN list-sessions -F "#{session_name}" 2>/dev/null || true)

echo "=== Hive Instance Status ==="
echo ""

TOTAL=0
UP=0

for dir in "$HIVE_DIR"/instances/instance-*/; do
    name=$(basename "$dir")
    TOTAL=$((TOTAL + 1))
    if echo "$RUNNING" | grep -q "^${name}$"; then
        echo "  [UP]   $name"
        UP=$((UP + 1))
    else
        echo "  [DOWN] $name"
    fi
done

echo ""
echo "$UP/$TOTAL instances running"
