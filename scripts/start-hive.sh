#!/bin/bash
# Hive — Start all instances (or a filtered subset)
# Each instance = 1 Discord channel = 1 Claude Code session in tmux.
#
# Usage:
#   bash scripts/start-hive.sh              # start every instance
#   bash scripts/start-hive.sh a            # start only rows with bot_label "a"
#   bash scripts/start-hive.sh --only a-general,b-sales
#
# Key battle-tested behaviors baked in:
#   - Uses long-lived OAuth tokens from .hive-tokens (via `claude setup-token`)
#     to avoid hourly auth refresh failures with many concurrent sessions.
#   - Passes CLAUDE_CONFIG_DIR per instance so multiple Claude Max
#     subscriptions can run side-by-side without leaking credentials.
#   - Creates the tmux session *first* then send-keys the claude command.
#     Inline new-session args break claude ≥2.1.109 under launchd (no TTY).
#     See: github.com/anthropics/claude-code/issues/40726
#   - Unsets TMUX so nested tmux doesn't refuse to start.
#   - Staggers launches by 3s to avoid tripping Discord Gateway rate limits.
#     See: github.com/anthropics/claude-code/issues/41964
#   - Auto-accepts the trust + bypass-permissions prompts.
#   - Issues `/effort max` after startup so the model doesn't downshift.

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/hive-config.sh"

# Don't nest tmux — if run from inside a tmux session, drop into the host server
unset TMUX 2>/dev/null || true

# --- Args ---
FILTER="${1:-all}"
ONLY=""
if [ "$FILTER" = "--only" ]; then
  ONLY="${2:-}"
  [ -z "$ONLY" ] && { echo "ERROR: --only requires a comma-separated list" >&2; exit 2; }
fi

# --- Launch ---

launch_instance() {
  local line="$1"
  parse_line "$line"
  local instance_dir="$inst_base/$instance"
  local discord_dir="$instance_dir/.claude/channels/discord"

  # Skip if instance directory doesn't exist yet
  if [ ! -d "$instance_dir" ]; then
    echo "[skip] $instance: directory missing ($instance_dir). Run add-channel.sh first."
    return
  fi

  # Resolve tokens
  local bot_token oauth_token
  bot_token="$(get_bot_token "$bot_label" "$inst_base" "$instance")"
  oauth_token="$(get_oauth_token "$bot_label")"

  if [ -z "$bot_token" ]; then
    echo "[skip] $instance: no Discord bot token. Put DISCORD_BOT_TOKEN=... in $HIVE_DIR/.env.$bot_label"
    return
  fi
  if [ -z "$oauth_token" ]; then
    echo "[warn] $instance: no CLAUDE_OAUTH_TOKEN_$(echo "$bot_label" | tr '[:lower:]' '[:upper:]') — instance will use interactive auth and break when the session token expires. Run scripts/setup-tokens.sh."
  fi

  # Pre-flight: refuse to start if access.json is missing or wide open.
  if ! validate_access_json "$discord_dir/access.json" "$instance"; then
    return
  fi

  echo "[$(date '+%H:%M:%S')] starting $instance  (bot=$bot_label, config=$config_dir)"

  # Kill any stale session with the same name
  "$TMUX_BIN" kill-session -t "$instance" 2>/dev/null || true
  sleep 1

  # Create empty session first to get a real PTY, then send-keys the command.
  # Inline args to new-session cause claude ≥2.1.109 to exit under launchd.
  "$TMUX_BIN" new-session -d -s "$instance"
  sleep 1

  # Tokens are written to a chmod-600 file on disk and sourced inside the pane,
  # never interpolated into the send-keys command. Otherwise the secrets would
  # sit in the pane's scrollback (and `tmux capture-pane` output) for the life
  # of the session.
  local env_file
  env_file="$(mktemp -t hive-env)"
  chmod 600 "$env_file"
  {
    printf 'export DISCORD_BOT_TOKEN=%q\n'        "$bot_token"
    printf 'export DISCORD_STATE_DIR=%q\n'        "$discord_dir"
    printf 'export CLAUDE_CONFIG_DIR=%q\n'        "$config_dir"
    [ -n "$oauth_token" ] && printf 'export CLAUDE_CODE_OAUTH_TOKEN=%q\n' "$oauth_token"
    printf 'export CLAUDE_CODE_DISABLE_ADAPTIVE_THINKING=1\n'
  } > "$env_file"

  # Source + immediately delete the env file so it never lingers on disk after
  # claude has inherited the env. `set -a` exports every var the file defines.
  local cmd
  printf -v cmd 'cd %q && set -a && . %q && set +a && rm -f %q && claude --model sonnet --dangerously-skip-permissions --channels %q' \
    "$instance_dir" "$env_file" "$env_file" "plugin:discord@claude-plugins-official"

  "$TMUX_BIN" send-keys -t "$instance" "$cmd" Enter

  # Auto-accept: "Trust this folder?" (Enter) then "Bypass permissions?" (Down + Enter)
  sleep 5
  "$TMUX_BIN" send-keys -t "$instance" Enter
  sleep 3
  "$TMUX_BIN" send-keys -t "$instance" Down
  sleep 1
  "$TMUX_BIN" send-keys -t "$instance" Enter

  # Pin effort to max once the CLI is ready
  sleep 5
  "$TMUX_BIN" send-keys -t "$instance" "/effort max" Enter

  echo "[$(date '+%H:%M:%S')] $instance launched"
}

# Filter matches FILTER against bot_label, or ONLY against instance name
should_launch() {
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

COUNT=0
while IFS= read -r line; do
  [ -z "$line" ] && continue
  if should_launch "$line"; then
    launch_instance "$line"
    COUNT=$((COUNT + 1))
    sleep 3
  fi
done <<< "$HIVE"

echo
echo "=== Started $COUNT instance(s). Current tmux sessions: ==="
"$TMUX_BIN" list-sessions 2>/dev/null || echo "(none)"
echo
echo "Attach to one with: tmux attach -t <instance_name>"
echo "Stop all with:      bash scripts/stop-hive.sh"
echo "Status check:       bash scripts/hive-status.sh"
