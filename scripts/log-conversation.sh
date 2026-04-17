#!/bin/bash
# log-conversation.sh — Stop hook that appends each user/assistant exchange to
# a per-session markdown file. Greppable across every past conversation.
#
# Input: hook JSON on stdin (Claude Code Stop event)
# Output: markdown appended to $HIVE_DIR/session-logs/YYYY-MM-DD_<sess>.md

set -euo pipefail

HIVE_DIR="${HIVE_DIR:-$HOME/hive}"
LOG_DIR="$HIVE_DIR/session-logs"
mkdir -p "$LOG_DIR"

INPUT=$(cat)

SESSION_ID=$(echo "$INPUT" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('session_id','unknown'))" 2>/dev/null || echo "unknown")
ASSISTANT_MSG=$(echo "$INPUT" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('last_assistant_message',''))" 2>/dev/null || echo "")
TRANSCRIPT=$(echo "$INPUT" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('transcript_path',''))" 2>/dev/null || echo "")
CWD=$(echo "$INPUT" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('cwd',''))" 2>/dev/null || echo "")

# No assistant message = nothing to log
if [ -z "$ASSISTANT_MSG" ]; then
  echo '{}'
  exit 0
fi

DATE=$(date +%Y-%m-%d)
TIMESTAMP=$(date +%Y-%m-%dT%H:%M:%S)
SESSION_SHORT=$(echo "$SESSION_ID" | head -c 8)
LOG_FILE="$LOG_DIR/${DATE}_${SESSION_SHORT}.md"

# Pull the most recent user message from the JSONL transcript
USER_MSG=""
if [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ]; then
  USER_MSG=$(python3 - "$TRANSCRIPT" <<'PY' 2>/dev/null || echo ""
import json, sys
path = sys.argv[1]
last = ""
try:
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
                if msg.get('type') == 'human' or msg.get('role') == 'user':
                    content = msg.get('content', msg.get('message', ''))
                    if isinstance(content, list):
                        parts = []
                        for c in content:
                            if isinstance(c, dict) and c.get('type') == 'text':
                                parts.append(c['text'])
                            elif isinstance(c, str):
                                parts.append(c)
                        content = ' '.join(parts)
                    last = str(content)
            except json.JSONDecodeError:
                continue
except Exception:
    pass
print(last)
PY
)
fi

# Header on first append
if [ ! -f "$LOG_FILE" ]; then
  cat > "$LOG_FILE" <<HEADER
# Session Log — $DATE
**Session:** $SESSION_ID
**Directory:** $CWD
**Started:** $TIMESTAMP

---
HEADER
fi

# Truncate loudly-verbose messages so the log stays skimmable
MAX_LEN=3000
if [ ${#USER_MSG} -gt $MAX_LEN ]; then
  USER_MSG="${USER_MSG:0:$MAX_LEN}... [truncated]"
fi
if [ ${#ASSISTANT_MSG} -gt $MAX_LEN ]; then
  ASSISTANT_MSG="${ASSISTANT_MSG:0:$MAX_LEN}... [truncated]"
fi

{
  echo
  if [ -n "$USER_MSG" ]; then
    echo "### $TIMESTAMP — User"
    echo "$USER_MSG"
    echo
  fi
  echo "### $TIMESTAMP — Claude"
  echo "$ASSISTANT_MSG"
  echo
  echo "---"
} >> "$LOG_FILE"

echo '{}'
exit 0
