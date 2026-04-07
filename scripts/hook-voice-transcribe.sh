#!/usr/bin/env bash
# hook-voice-transcribe.sh — PostToolUse hook for auto-transcribing voice messages
# Called by Claude Code after download_attachment completes.
# Reads hook JSON from stdin, finds .ogg files, transcribes them,
# and outputs the transcript so Claude sees it in the conversation.

set -euo pipefail

SCRIPT_DIR="$(dirname "$0")"
TRANSCRIBE="$SCRIPT_DIR/transcribe-voice.sh"

# Read the hook input from stdin
INPUT=$(cat)

# Extract .ogg file path from tool_result using python3 for reliable JSON parsing
OGG_PATH=$(echo "$INPUT" | python3 -c "
import sys, json, re
data = json.load(sys.stdin)
result = str(data.get('tool_result', ''))
# Find .ogg file path in the result
match = re.search(r'(/[^\s\"]+\.ogg)', result)
if match:
    print(match.group(1))
" 2>/dev/null || echo "")

# Fallback: search all possible inbox locations for recently downloaded .ogg
if [[ -z "$OGG_PATH" ]] || [[ ! -f "$OGG_PATH" ]]; then
  HIVE_DIR="${HIVE_DIR:-$HOME/hive}"
  SEARCH_DIRS=(
    "${DISCORD_STATE_DIR:-}/inbox"
    "$HOME/.claude/channels/discord/inbox"
    "$HIVE_DIR/instances"/*/".claude/channels/discord/inbox"
  )
  for dir in "${SEARCH_DIRS[@]}"; do
    if [[ -d "$dir" ]]; then
      FOUND=$(find "$dir" -name "*.ogg" -newermt "15 seconds ago" 2>/dev/null | sort -r | head -1 || echo "")
      if [[ -n "$FOUND" ]] && [[ -f "$FOUND" ]]; then
        OGG_PATH="$FOUND"
        break
      fi
    fi
  done
fi

# No .ogg file to process — exit silently (non-ogg attachment)
if [[ -z "$OGG_PATH" ]] || [[ ! -f "$OGG_PATH" ]]; then
  exit 0
fi

# Check if already transcribed (sidecar exists)
if [[ -f "${OGG_PATH}.transcript.txt" ]]; then
  TRANSCRIPT=$(cat "${OGG_PATH}.transcript.txt")
else
  # Transcribe with sidecar so we don't re-transcribe on retry
  TRANSCRIPT=$("$TRANSCRIBE" "$OGG_PATH" --sidecar 2>/dev/null || echo "[transcription failed]")
fi

# Output transcript to stdout — Claude Code shows this in the conversation
python3 -c "
import json, sys
transcript = sys.stdin.read().strip()
print(json.dumps({'hookSpecificOutput': {'message': 'VOICE TRANSCRIPT: ' + transcript}}))
" <<< "$TRANSCRIPT"
