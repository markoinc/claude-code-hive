#!/bin/bash
# Hive — Stop all instances
set -euo pipefail

TMUX_BIN="/opt/homebrew/bin/tmux"

echo "Stopping all hive instances..."
for session in $($TMUX_BIN list-sessions -F "#{session_name}" 2>/dev/null | grep "^instance-"); do
    echo "  Killing $session..."
    $TMUX_BIN kill-session -t "$session" 2>/dev/null || true
done

echo "All instances stopped."
$TMUX_BIN list-sessions 2>/dev/null || echo "No remaining tmux sessions."
