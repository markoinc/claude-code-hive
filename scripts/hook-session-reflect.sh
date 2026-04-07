#!/bin/bash
# hook-session-reflect.sh — End-of-session reflection pipeline
# Fires on Stop event. Mines the session transcript for important facts,
# decisions, and patterns. Stores them in mem0 for cross-session recall.
# Also writes to memory/reflections/ for human review in Obsidian.

set -euo pipefail

MEM0_URL="${MEM0_URL:-http://localhost:8420}"
HIVE_DIR="${HIVE_DIR:-$HOME/hive}"
REFLECTIONS_DIR="$HIVE_DIR/memory/reflections"
mkdir -p "$REFLECTIONS_DIR"

# Read hook input from stdin
INPUT=$(cat)

# Extract transcript path and session metadata
TRANSCRIPT=$(echo "$INPUT" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('transcript_path',''))" 2>/dev/null || echo "")
CWD=$(echo "$INPUT" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('cwd',''))" 2>/dev/null || echo "")
SESSION_ID=$(echo "$INPUT" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('session_id','unknown'))" 2>/dev/null || echo "unknown")

# Determine agent_id from CWD
AGENT_ID="unknown"
if echo "$CWD" | grep -q "instances/"; then
  AGENT_ID=$(echo "$CWD" | sed 's|.*/instances/||' | cut -d/ -f1)
fi

# Skip if no transcript
if [ -z "$TRANSCRIPT" ] || [ ! -f "$TRANSCRIPT" ]; then
  echo '{}'
  exit 0
fi

# Extract the conversation content (last 50 exchanges max)
CONVERSATION=$(python3 -c "
import json, sys

messages = []
try:
    with open('$TRANSCRIPT', 'r') as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
                role = msg.get('type', msg.get('role', ''))
                content = msg.get('content', msg.get('message', ''))
                if isinstance(content, list):
                    parts = []
                    for c in content:
                        if isinstance(c, dict) and c.get('type') == 'text':
                            parts.append(c['text'])
                        elif isinstance(c, str):
                            parts.append(c)
                    content = ' '.join(parts)
                content = str(content)[:500]
                if role in ('human', 'user'):
                    messages.append(f'USER: {content}')
                elif role in ('assistant',):
                    messages.append(f'ASSISTANT: {content}')
            except json.JSONDecodeError:
                continue
except Exception:
    pass

for m in messages[-50:]:
    print(m)
" 2>/dev/null || echo "")

# Skip very short sessions (< 3 exchanges)
LINE_COUNT=$(echo "$CONVERSATION" | wc -l | tr -d ' ')
if [ "$LINE_COUNT" -lt 3 ]; then
  echo '{}'
  exit 0
fi

# Extract facts using pattern matching (no LLM call — stays fast)
FACTS=$(python3 << 'PYEOF'
import re, sys

conversation = sys.stdin.read()
facts = []

# Quality gate: only extract lines that pass at least one filter
patterns = [
    (r'(?i)(approv|decided|agreed|confirmed|yes.*do it|go ahead)', 'decision'),
    (r'\$[\d,]+\.?\d*|\d+k\b|\d+/(?:week|month|day)', 'financial'),
    (r'(?:saved|created|built|wrote|updated).*(?:scripts?/|data/|memory/|\.py|\.sh|\.md|\.csv)', 'artifact'),
    (r'(?:done|completed|finished|deployed|fixed|built|installed)', 'outcome'),
    (r'(?:blocked|broken|failed|error|cant|issue|bug|down)', 'blocker'),
    (r'(?:api.?key|token|credential|password|account|login)', 'credential'),
]

for line in conversation.split('\n'):
    line = line.strip()
    if not line or len(line) < 20:
        continue
    for pattern, category in patterns:
        if re.search(pattern, line, re.IGNORECASE):
            clean = line.replace('USER: ', '').replace('ASSISTANT: ', '')
            if len(clean) > 300:
                clean = clean[:300] + '...'
            facts.append(f'[{category}] {clean}')
            break

seen = set()
unique = []
for f in facts:
    key = f[:80].lower()
    if key not in seen:
        seen.add(key)
        unique.append(f)

for f in unique[:10]:
    print(f)
PYEOF
<< EOF
$CONVERSATION
EOF
)

# Skip if no facts extracted
if [ -z "$FACTS" ]; then
  echo '{}'
  exit 0
fi

DATE=$(date +%Y-%m-%d)
TIMESTAMP=$(date +%Y-%m-%dT%H:%M:%S)

# Store each fact in mem0
echo "$FACTS" | while IFS= read -r fact; do
  [ -z "$fact" ] && continue
  JSON_CONTENT=$(python3 -c "
import json, sys
content = sys.stdin.read().strip()
print(json.dumps({'content': f'[{\"$AGENT_ID\"} | $DATE] {content}', 'user_id': 'hive'}))
" <<< "$fact")

  curl -s -X POST "$MEM0_URL/memories" \
    -H "Content-Type: application/json" \
    -d "$JSON_CONTENT" >/dev/null 2>&1 &
done

wait

# Write to reflections file for Obsidian
REFLECTION_FILE="$REFLECTIONS_DIR/${DATE}.md"
{
  if [ ! -f "$REFLECTION_FILE" ]; then
    echo "# Reflections — $DATE"
    echo ""
  fi
  echo "## $AGENT_ID @ $TIMESTAMP"
  echo "$FACTS"
  echo ""
} >> "$REFLECTION_FILE"

echo '{}'
exit 0
