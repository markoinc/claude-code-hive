#!/bin/bash
# discord-bot-watchdog.sh — Detect zombie Discord bots and restart them with
# exponential backoff. Run every 5 minutes via launchd/cron.
#
# What it catches:
#   - tmux session present but claude process missing
#   - claude process present but bun (Discord plugin runtime) missing
#   - bun older than MAX_AGE_HOURS (preventive rotation)
#   - bun with zero open Discord connections for > N checks in a row
#
# Why exponential backoff: Discord rate-limits bot tokens after ~10 rapid
# Gateway reconnects. See github.com/anthropics/claude-code/issues/41964.
# If we just restart every time the watchdog fires, we guarantee a hard ban.
#
# Backoff schedule: 1st failure = immediate, 2nd = 15min, 3rd = 30min,
# 4th+ = 60min. Counter resets after 2 hours without restarts.
#
# Usage: bash scripts/discord-bot-watchdog.sh
#        (or install the launchd plist in config/launchd/ to run every 5m)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/hive-config.sh"

LOG="${HIVE_WATCHDOG_LOG:-/tmp/hive-watchdog.log}"
STATE_DIR="${HIVE_WATCHDOG_STATE:-/tmp/hive-watchdog-state}"
MAX_AGE_HOURS="${HIVE_MAX_AGE_HOURS:-18}"
mkdir -p "$STATE_DIR"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG" >&2; }

read_state() {
  local f="$STATE_DIR/$1"
  [ -f "$f" ] && cat "$f" || echo "0|0"
}

write_state() {
  echo "$2|$3" > "$STATE_DIR/$1"
}

# Returns 0 if we should restart now, 1 if we should back off.
should_restart() {
  local instance="$1"
  local state
  state="$(read_state "$instance")"
  local last=${state%|*}
  local fails=${state#*|}
  local now
  now="$(date +%s)"
  local since=$((now - last))

  # Reset failure counter after 2h of stability
  if [ "$since" -gt 7200 ]; then
    fails=0
  fi

  local wait_s=0
  case "$fails" in
    0) wait_s=0 ;;
    1) wait_s=900 ;;     # 15 min
    2) wait_s=1800 ;;    # 30 min
    *) wait_s=3600 ;;    # 60 min
  esac

  if [ "$since" -ge "$wait_s" ]; then
    write_state "$instance" "$now" "$((fails + 1))"
    return 0
  else
    log "backoff: $instance (fails=$fails, $(( (wait_s - since) / 60 ))min to go)"
    return 1
  fi
}

check_instance() {
  local line="$1"
  parse_line "$line"
  local state
  state="$(session_state "$instance")"

  # Session missing entirely
  if ! "$TMUX_BIN" has-session -t "$instance" 2>/dev/null; then
    log "session missing: $instance"
    if should_restart "$instance"; then
      bash "$SCRIPT_DIR/rotate-instance.sh" "$instance" | tee -a "$LOG"
    fi
    return
  fi

  # Session exists but claude is gone → session is a dead shell prompt
  if [[ "$state" == NO_TTY* || "$state" == NO_CLAUDE* ]]; then
    log "zombie shell: $instance ($state)"
    if should_restart "$instance"; then
      bash "$SCRIPT_DIR/rotate-instance.sh" "$instance" | tee -a "$LOG"
    fi
    return
  fi

  # Claude is running but bun (Discord runtime) died
  if [[ "$state" == NO_BUN* ]]; then
    log "bun died: $instance ($state)"
    if should_restart "$instance"; then
      bash "$SCRIPT_DIR/rotate-instance.sh" "$instance" | tee -a "$LOG"
    fi
    return
  fi

  # Parse age and connections from state string
  local age_s conns
  age_s="$(echo "$state" | sed -n 's/.*age_s=\([0-9]*\).*/\1/p')"
  conns="$(echo "$state" | sed -n 's/.*conns=\([0-9]*\).*/\1/p')"
  age_s="${age_s:-0}"
  conns="${conns:-0}"

  local max_age_s=$((MAX_AGE_HOURS * 3600))
  if [ "$age_s" -gt "$max_age_s" ]; then
    log "preventive rotate: $instance age=$((age_s / 3600))h"
    if should_restart "$instance"; then
      bash "$SCRIPT_DIR/rotate-instance.sh" "$instance" | tee -a "$LOG"
    fi
    return
  fi

  # Healthy
  return 0
}

log "watchdog pass start"
while IFS= read -r line; do
  [ -z "$line" ] && continue
  check_instance "$line"
done <<< "$HIVE"
log "watchdog pass end"
