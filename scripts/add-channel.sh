#!/bin/bash
# add-channel.sh — Interactively add a new Discord channel to the hive.
#
# Prompts for the channel ID, bot label, and workspace purpose, then:
#   - Appends a row to config/instances.tsv
#   - Creates $inst_base/$instance/.claude/channels/discord/{access.json,inbox/}
#   - Creates $inst_base/$instance/.claude/settings.json
#   - Creates $inst_base/$instance/CLAUDE.md from the template
#
# After running, launch the new instance with:
#   bash scripts/rotate-instance.sh <instance_name>

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HIVE_DIR="${HIVE_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export HIVE_DIR

REGISTRY="$HIVE_DIR/config/instances.tsv"
if [ ! -f "$REGISTRY" ]; then
  cp "$HIVE_DIR/config/instances.tsv.example" "$REGISTRY"
  # Remove the sample rows so the first real row is clean
  sed -i.bak '/^[^#]/d' "$REGISTRY" && rm -f "$REGISTRY.bak"
fi

echo "=== Add a new hive instance ==="
read -r -p "Instance name (e.g. a-sales): " INSTANCE
read -r -p "Bot label (e.g. a): " BOT_LABEL
read -r -p "Discord channel ID: " CHANNEL_ID
read -r -p "Purpose (short description for CLAUDE.md): " PURPOSE
read -r -p "CLAUDE_CONFIG_DIR [default: \$HOME/.hive-$BOT_LABEL]: " CONFIG_DIR
CONFIG_DIR="${CONFIG_DIR:-$HOME/.hive-$BOT_LABEL}"
read -r -p "Instance base dir [default: $HIVE_DIR/instances]: " INST_BASE
INST_BASE="${INST_BASE:-$HIVE_DIR/instances}"
read -r -p "Your Discord user ID (owner): " OWNER_ID
read -r -p "Additional user IDs (comma-separated, blank for none): " EXTRA_IDS

INSTANCE_DIR="$INST_BASE/$INSTANCE"
if [ -d "$INSTANCE_DIR" ]; then
  echo "ERROR: $INSTANCE_DIR already exists." >&2
  exit 1
fi

# Build allowlist
ALLOW_LIST="\"$OWNER_ID\""
if [ -n "$EXTRA_IDS" ]; then
  for id in $(echo "$EXTRA_IDS" | tr ',' ' '); do
    ALLOW_LIST="$ALLOW_LIST, \"$(echo "$id" | tr -d ' ')\""
  done
fi

mkdir -p "$INSTANCE_DIR/.claude/channels/discord/inbox"

cat > "$INSTANCE_DIR/.claude/channels/discord/access.json" <<EOF
{
  "dmPolicy": "deny",
  "allowFrom": [$ALLOW_LIST],
  "groups": {
    "$CHANNEL_ID": {
      "requireMention": false,
      "allowFrom": [$ALLOW_LIST]
    }
  },
  "pending": {}
}
EOF

cp "$HIVE_DIR/config/settings.json.instance.example" "$INSTANCE_DIR/.claude/settings.json"

sed \
  -e "s|__INSTANCE__|$INSTANCE|g" \
  -e "s|__CHANNEL_ID__|$CHANNEL_ID|g" \
  -e "s|__BOT_LABEL__|$BOT_LABEL|g" \
  -e "s|__PURPOSE__|$PURPOSE|g" \
  "$HIVE_DIR/config/instance-claude.md.example" > "$INSTANCE_DIR/CLAUDE.md"

# Append the row to the registry
echo "$INSTANCE|$CONFIG_DIR|$INST_BASE|$CHANNEL_ID|$BOT_LABEL" >> "$REGISTRY"

# Ensure the CLAUDE_CONFIG_DIR exists with a shared plugins symlink
mkdir -p "$CONFIG_DIR"
if [ ! -e "$CONFIG_DIR/plugins" ]; then
  ln -s "$HOME/.claude/plugins" "$CONFIG_DIR/plugins" 2>/dev/null || true
fi

echo
echo "Created:"
echo "  $INSTANCE_DIR/"
echo "  $INSTANCE_DIR/.claude/channels/discord/access.json"
echo "  $INSTANCE_DIR/CLAUDE.md"
echo "  appended to $REGISTRY"
echo
echo "Next:"
echo "  1. If bot label '$BOT_LABEL' is new, put DISCORD_BOT_TOKEN=... in $HIVE_DIR/.env.$BOT_LABEL"
echo "  2. Launch it:  bash $SCRIPT_DIR/rotate-instance.sh $INSTANCE"
