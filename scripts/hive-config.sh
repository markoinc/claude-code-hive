#!/bin/bash
# hive-config.sh — Shared configuration for all hive scripts
# Source this from any hive script to load the instance registry + helpers.
#
# Usage:   source "$(dirname "$0")/hive-config.sh"
#
# The instance registry is defined in $HIVE_DIR/config/instances.tsv
# (copy instances.tsv.example and edit). Pipe-delimited, one line per instance:
#
#   instance_name|config_dir|instance_base|channel_id|bot_label
#
# - instance_name  Short name for the tmux session + directory (e.g. "a-general")
# - config_dir     $CLAUDE_CONFIG_DIR for this instance (isolates one Claude Max
#                  subscription from another). Typical values: $HOME/.hive-a, $HOME/.hive-b
# - instance_base  Parent directory containing the instance folder. Usually
#                  $HIVE_DIR/instances
# - channel_id     Discord channel ID the instance is locked to
# - bot_label      Logical name used to look up the bot token
#                  (see $HIVE_DIR/.env.<bot_label>)

set -u

# --- Paths ---
HIVE_DIR="${HIVE_DIR:-$HOME/hive}"
TMUX_BIN="${TMUX_BIN:-$(command -v tmux || echo /opt/homebrew/bin/tmux)}"
HIVE_INSTANCES_FILE="${HIVE_INSTANCES_FILE:-$HIVE_DIR/config/instances.tsv}"
HIVE_TOKENS_FILE="${HIVE_TOKENS_FILE:-$HIVE_DIR/.hive-tokens}"

# --- Load Claude OAuth tokens (if present) ---
# Created by scripts/setup-tokens.sh via `claude setup-token`.
# These are long-lived (1 year) and avoid hourly OAuth refresh drama.
# Expected variables: CLAUDE_OAUTH_TOKEN_<BOT_LABEL_UPPERCASED>
if [ -f "$HIVE_TOKENS_FILE" ]; then
  # shellcheck disable=SC1090
  source "$HIVE_TOKENS_FILE"
fi

# --- Load instance registry ---
if [ ! -f "$HIVE_INSTANCES_FILE" ]; then
  echo "ERROR: Instance registry not found at $HIVE_INSTANCES_FILE" >&2
  echo "Copy config/instances.tsv.example to $HIVE_INSTANCES_FILE and edit." >&2
  return 1 2>/dev/null || exit 1
fi

# HIVE is a newline-delimited list: instance|config_dir|instance_base|channel_id|bot_label
HIVE="$(grep -v '^\s*#' "$HIVE_INSTANCES_FILE" | grep -v '^\s*$')"
export HIVE TMUX_BIN HIVE_DIR HIVE_INSTANCES_FILE HIVE_TOKENS_FILE

# --- Helpers ---

# Read a bot token for a given bot_label from $HIVE_DIR/.env.<bot_label>
# Falls back to instance-level .env if present.
get_bot_token() {
  local bot_label="$1"
  local inst_base="$2"
  local instance="$3"
  local inst_env="$inst_base/$instance/.claude/channels/discord/.env"
  local bot_env="$HIVE_DIR/.env.$bot_label"

  if [ -f "$inst_env" ]; then
    grep '^DISCORD_BOT_TOKEN=' "$inst_env" | head -1 | cut -d= -f2-
    return
  fi
  if [ -f "$bot_env" ]; then
    grep '^DISCORD_BOT_TOKEN=' "$bot_env" | head -1 | cut -d= -f2-
    return
  fi
  echo ""
}

# Look up the long-lived OAuth token variable for a bot label.
# Example: bot_label "a" → $CLAUDE_OAUTH_TOKEN_A
get_oauth_token() {
  local bot_label="$1"
  local upper
  upper="$(echo "$bot_label" | tr '[:lower:]-' '[:upper:]_')"
  local var="CLAUDE_OAUTH_TOKEN_$upper"
  echo "${!var-}"
}

# Refuse to start an instance with an unsafe access.json. Combined with
# `--dangerously-skip-permissions` and the auto-allow PermissionRequest hook,
# access.json is the ONLY thing standing between an inbound Discord message
# and arbitrary code execution as the host user. A missing file, empty
# `allowFrom`, or `dmPolicy` other than `"deny"` would mean any DM-er has shell.
#
# Returns 0 if safe to launch, 1 otherwise (with a printed reason).
validate_access_json() {
  local access_file="$1"
  local instance="$2"

  if [ ! -f "$access_file" ]; then
    echo "[refuse] $instance: $access_file missing — refusing to start (would expose dangerous-permissions session)." >&2
    return 1
  fi

  if ! command -v jq >/dev/null 2>&1; then
    echo "[refuse] $instance: \`jq\` not found — required to validate access.json safely. Install with \`brew install jq\`." >&2
    return 1
  fi

  if ! jq -e . "$access_file" >/dev/null 2>&1; then
    echo "[refuse] $instance: $access_file is not valid JSON." >&2
    return 1
  fi

  local dm_policy allow_count
  dm_policy="$(jq -r '.dmPolicy // ""' "$access_file")"
  allow_count="$(jq -r '(.allowFrom // []) | length' "$access_file")"

  if [ "$dm_policy" != "deny" ]; then
    echo "[refuse] $instance: access.json dmPolicy is \"$dm_policy\", expected \"deny\". Anyone DMing the bot would reach a session running with --dangerously-skip-permissions." >&2
    return 1
  fi

  if [ "$allow_count" = "0" ]; then
    echo "[refuse] $instance: access.json allowFrom is empty. With no allowlist, anyone in any channel the bot can read would have shell." >&2
    return 1
  fi

  if jq -e '.allowFrom | index("YOUR_DISCORD_USER_ID")' "$access_file" >/dev/null 2>&1; then
    echo "[refuse] $instance: access.json still has the placeholder \"YOUR_DISCORD_USER_ID\" — fill in your real Discord user ID before starting." >&2
    return 1
  fi

  return 0
}

# Snapshot the runtime state of a tmux session + its claude + bun processes.
# Output: "claude=<pid> bun=<pid> conns=<n> age_s=<seconds>" or error token.
session_state() {
  local session="$1"
  local tty
  tty=$("$TMUX_BIN" list-panes -t "$session:0" -F '#{pane_tty}' 2>/dev/null | head -1 | sed 's|/dev/||')
  [ -z "$tty" ] && { echo "NO_TTY"; return; }
  local claude_pid
  claude_pid=$(ps -t "$tty" -o pid=,comm= 2>/dev/null | awk '$2=="claude"{print $1}' | head -1)
  [ -z "$claude_pid" ] && { echo "NO_CLAUDE"; return; }
  local bun_pid
  bun_pid=$(pgrep -P "$claude_pid" -f "bun.*discord" 2>/dev/null | head -1)
  [ -z "$bun_pid" ] && { echo "NO_BUN claude=$claude_pid"; return; }
  local conns
  conns=$(lsof -p "$bun_pid" -i -sTCP:ESTABLISHED 2>/dev/null | wc -l | tr -d ' ')
  # Parse ps etime (H:MM:SS or D-H:MM:SS) into seconds
  local etime
  etime=$(ps -o etime= -p "$bun_pid" 2>/dev/null | tr -d ' ')
  local age_s=0
  if [ -n "$etime" ]; then
    local days=0
    if [[ "$etime" == *-* ]]; then
      days=${etime%%-*}
      etime=${etime#*-}
    fi
    local h m s
    IFS=: read -r h m s <<< "$etime"
    if [ -z "$s" ]; then s=$m; m=$h; h=0; fi
    age_s=$(( 10#$days*86400 + 10#$h*3600 + 10#$m*60 + 10#$s ))
  fi
  echo "claude=$claude_pid bun=$bun_pid conns=$conns age_s=$age_s"
}

# Iterate over the registry. Calls `$1 line` for each non-comment line.
for_each_instance() {
  local callback="$1"
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    "$callback" "$line"
  done <<< "$HIVE"
}

# Parse a registry line into the named variables in the current shell.
# Usage: parse_line "$line" && echo "$instance $config_dir ..."
parse_line() {
  IFS='|' read -r instance config_dir inst_base channel_id bot_label <<< "$1"
  export instance config_dir inst_base channel_id bot_label
}
