#!/bin/bash
# housekeeping.sh — Weekly memory maintenance
# Run via cron: 0 3 * * 0 bash ~/hive/scripts/housekeeping.sh
#
# 1. Lists all memories from mem0
# 2. Identifies duplicates
# 3. Flags old memories (>30 days)
# 4. Generates summary report

set -euo pipefail

MEM0_URL="${MEM0_URL:-http://localhost:8420}"
HIVE_DIR="${HIVE_DIR:-$HOME/hive}"
DATE=$(date +%Y-%m-%d)
REPORT_DIR="$HIVE_DIR/memory/housekeeping"
mkdir -p "$REPORT_DIR"
REPORT="$REPORT_DIR/${DATE}-housekeeping.md"

echo "# Housekeeping Report — $DATE" > "$REPORT"
echo "" >> "$REPORT"

TOTAL=$(curl -s "$MEM0_URL/memories" 2>/dev/null | python3 -c "
import json, sys
d = json.load(sys.stdin)
results = d.get('memories', {}).get('results', [])
print(len(results))
" 2>/dev/null || echo "0")

echo "## Stats" >> "$REPORT"
echo "- Total memories: $TOTAL" >> "$REPORT"
echo "" >> "$REPORT"

python3 << 'PYEOF' >> "$REPORT"
import json, os
from datetime import datetime, timedelta
from collections import defaultdict

MEM0_URL = os.environ.get("MEM0_URL", "http://localhost:8420")

try:
    import httpx
    resp = httpx.get(f"{MEM0_URL}/memories", timeout=10)
    data = resp.json()
except Exception:
    import urllib.request
    with urllib.request.urlopen(f"{MEM0_URL}/memories") as r:
        data = json.loads(r.read())

results = data.get("memories", {}).get("results", [])
if not results:
    print("No memories to analyze.")
    exit(0)

seen = defaultdict(list)
for m in results:
    key = m.get("memory", "")[:50].lower().strip()
    seen[key].append(m)

duplicates = {k: v for k, v in seen.items() if len(v) > 1}

print("## Duplicates Found")
if duplicates:
    for key, mems in duplicates.items():
        print(f"- **{key[:60]}...** ({len(mems)} copies)")
        for m in mems[1:]:
            print(f"  - Delete candidate: `{m['id'][:8]}`")
else:
    print("None found.")

print()

now = datetime.now()
cutoff = now - timedelta(days=30)
old = []
for m in results:
    created = m.get("created_at", "")
    if created:
        try:
            dt = datetime.fromisoformat(created.replace("Z", "+00:00").split("+")[0].split("-07:00")[0])
            if dt < cutoff:
                old.append(m)
        except:
            pass

print("## Old Memories (>30 days)")
if old:
    for m in old:
        print(f"- `{m['id'][:8]}` | {m.get('created_at','?')[:10]} | {m.get('memory','')[:60]}")
else:
    print("None found.")

print()
print(f"## Summary")
print(f"- Total: {len(results)}")
print(f"- Duplicates: {sum(len(v)-1 for v in duplicates.values())}")
print(f"- Old (>30d): {len(old)}")
print(f"- Healthy: {len(results) - sum(len(v)-1 for v in duplicates.values()) - len(old)}")
PYEOF

echo "" >> "$REPORT"
echo "Report saved to: $REPORT"
cat "$REPORT"
