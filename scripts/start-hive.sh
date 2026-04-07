#!/bin/bash
# Hive — Start all instances
# Each instance = 1 Discord channel = 1 Claude Code session in tmux
#
# Usage: bash ~/hive/scripts/start-hive.sh [bot-a|bot-b|all]
#   bot-a  — start only Bot A instances
#   bot-b  — start only Bot B instances
#   all    — start all (default)

set -euo pipefail

TMUX_BIN="/opt/homebrew/bin/tmux"
HIVE_DIR="${HIVE_DIR:-$HOME/hive}"

# === CONFIGURE THESE ===
# Bot A instances (your primary bot)
A_DIR="$HIVE_DIR/instances"
A_TOKEN_FILE="$HIVE_DIR/.env.bot-a"
A_INSTANCES=("instance-general" "instance-sales" "instance-projects")

# Bot B instances (optional second bot for more channels)
B_DIR="$HIVE_DIR/instances"
B_TOKEN_FILE="$HIVE_DIR/.env.bot-b"
B_INSTANCES=("instance-recruiting" "instance-accounting" "instance-strategy")
# === END CONFIG ===

MODE="${1:-all}"

load_token() {
    local token_file="$1"
    if [[ -f "$token_file" ]]; then
        grep DISCORD_BOT_TOKEN "$token_file" | cut -d= -f2
    else
        echo ""
    fi
}

launch_instance() {
    local name="$1"
    local dir="$2"
    local bot_token="$3"
    local discord_dir="$dir/.claude/channels/discord"

    echo "[$(date)] Starting $name..."

    # Kill existing session
    $TMUX_BIN kill-session -t "$name" 2>/dev/null || true
    sleep 1

    # Launch in tmux with per-instance bot token and state dir
    $TMUX_BIN new-session -d -s "$name" \
        "cd $dir && DISCORD_BOT_TOKEN=$bot_token DISCORD_STATE_DIR=$discord_dir claude --dangerously-skip-permissions --channels 'plugin:discord@claude-plugins-official'"

    # Auto-accept prompts (Claude Code startup)
    sleep 5
    $TMUX_BIN send-keys -t "$name" Enter
    sleep 3
    $TMUX_BIN send-keys -t "$name" Down
    sleep 1
    $TMUX_BIN send-keys -t "$name" Enter

    echo "[$(date)] $name started"
}

# Launch Bot A instances
if [[ "$MODE" == "bot-a" || "$MODE" == "all" ]]; then
    A_TOKEN=$(load_token "$A_TOKEN_FILE")
    if [[ -z "$A_TOKEN" ]]; then
        echo "ERROR: Bot A token not found at $A_TOKEN_FILE"
        exit 1
    fi
    echo ""
    echo "=== Starting Bot A instances (${#A_INSTANCES[@]}) ==="
    for instance in "${A_INSTANCES[@]}"; do
        launch_instance "$instance" "$A_DIR/$instance" "$A_TOKEN"
        sleep 3  # Stagger launches to avoid rate limits
    done
fi

# Launch Bot B instances
if [[ "$MODE" == "bot-b" || "$MODE" == "all" ]]; then
    B_TOKEN=$(load_token "$B_TOKEN_FILE")
    if [[ -z "$B_TOKEN" ]]; then
        echo "WARNING: Bot B token not found at $B_TOKEN_FILE — skipping Bot B instances"
    else
        echo ""
        echo "=== Starting Bot B instances (${#B_INSTANCES[@]}) ==="
        for instance in "${B_INSTANCES[@]}"; do
            launch_instance "$instance" "$B_DIR/$instance" "$B_TOKEN"
            sleep 3
        done
    fi
fi

echo ""
echo "=== Hive Status ==="
$TMUX_BIN list-sessions 2>/dev/null || echo "No tmux sessions found"
echo ""
echo "To attach to any instance: tmux attach -t <name>"
echo "To stop all: bash ~/hive/scripts/stop-hive.sh"
