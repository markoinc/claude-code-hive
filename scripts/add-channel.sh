#!/bin/bash
# add-channel.sh — Add a new Discord channel as a hive instance
# Creates the instance directory, CLAUDE.md, access.json, and settings.json

set -euo pipefail

HIVE_DIR="${HIVE_DIR:-$HOME/hive}"

echo "=== Add New Hive Instance ==="
echo ""

read -p "Instance name (e.g. instance-sales): " INSTANCE_NAME
read -p "Discord channel ID: " CHANNEL_ID
read -p "Discord channel name (e.g. #sales): " CHANNEL_DISPLAY
read -p "Workspace purpose (e.g. Sales pipeline, deals, client management): " PURPOSE
read -p "Your Discord user ID: " OWNER_ID
read -p "Additional user IDs (comma-separated, or blank): " EXTRA_IDS

INSTANCE_DIR="$HIVE_DIR/instances/$INSTANCE_NAME"

if [[ -d "$INSTANCE_DIR" ]]; then
    echo "ERROR: Instance already exists at $INSTANCE_DIR"
    exit 1
fi

# Create directory structure
mkdir -p "$INSTANCE_DIR/.claude/channels/discord/inbox"

# Create access.json
ALLOW_LIST="\"$OWNER_ID\""
if [[ -n "$EXTRA_IDS" ]]; then
    for id in $(echo "$EXTRA_IDS" | tr ',' ' '); do
        ALLOW_LIST="$ALLOW_LIST, \"$(echo $id | tr -d ' ')\""
    done
fi

cat > "$INSTANCE_DIR/.claude/channels/discord/access.json" << EOF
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

# Create settings.json
cat > "$INSTANCE_DIR/.claude/settings.json" << 'EOF'
{
    "permissions": {
        "allow": [
            "Read", "Glob", "Grep", "Write", "Edit", "Bash(*)",
            "mcp__*", "WebFetch", "WebSearch", "Agent", "Task*", "Notebook*"
        ]
    }
}
EOF

# Create workspace
WORKSPACE_NAME=$(echo "$INSTANCE_NAME" | sed 's/instance-//')
mkdir -p "$HIVE_DIR/workspaces/$WORKSPACE_NAME"
cat > "$HIVE_DIR/workspaces/$WORKSPACE_NAME/CONTEXT.md" << EOF
# $CHANNEL_DISPLAY Workspace

## Purpose
$PURPOSE

## Status
New workspace — no history yet.
EOF

# Create CLAUDE.md from template
cat > "$INSTANCE_DIR/CLAUDE.md" << EOF
# Hive — $INSTANCE_NAME

## Identity
You are a specialized hive instance. You handle ONLY the **$CHANNEL_DISPLAY** Discord channel.

## Your Channel
**$CHANNEL_DISPLAY** — $PURPOSE

## Your Workspace
Primary data: ~/hive/workspaces/$WORKSPACE_NAME/
Shared data: ~/hive/shared/
Memory: ~/hive/memory/
Tasks: ~/hive/tasks/

## File Access
You can read any file under ~/hive/. Write operations should stay within your workspace.

## Session Protocol
**START:** Read ~/hive/PROGRESS.md. Read your workspace CONTEXT.md.
**END:** Update ~/hive/PROGRESS.md with what was accomplished.
**Daily notes:** Write to ~/hive/memory/\$(date +%Y-%m-%d).md

## What You Handle
- $PURPOSE

## What You Do NOT Handle
- Other channels (you only see $CHANNEL_DISPLAY)

## Rules
- Keep Discord responses SHORT and actionable
- For tasks >10 seconds: reply "On it" immediately, then do work, then reply with results
- NEVER write to ~/.claude/, ~/.config/, ~/.ssh/ or any dot-directory outside your workspace
- Important decisions -> ~/hive/memory/\$(date +%Y-%m-%d).md

## Conversation Continuity (CRITICAL)
You lose context between messages. On EVERY incoming Discord message, BEFORE responding:
1. Use \`fetch_messages\` to pull the last 15 messages from the channel
2. Read them to understand the conversation thread
3. NEVER say "I don't have memory between sessions" — just fetch the history silently

## Shared Memory (mem0)
Use \`memory_search\` before responding to context questions.
Use \`memory_store\` after completing work to save key facts.
Tag your agent_id ("$INSTANCE_NAME") when storing.

## Session Reflection (Auto)
A hook runs at end of each session extracting key facts to mem0 + Obsidian. You don't need to trigger this manually.
EOF

echo ""
echo "=== Instance Created ==="
echo "  Directory: $INSTANCE_DIR"
echo "  Workspace: $HIVE_DIR/workspaces/$WORKSPACE_NAME/"
echo "  Channel: $CHANNEL_DISPLAY ($CHANNEL_ID)"
echo ""
echo "Next steps:"
echo "  1. Add the bot token to: $INSTANCE_DIR/.claude/channels/discord/.env"
echo "     Format: DISCORD_BOT_TOKEN=your_token_here"
echo "  2. Add '$INSTANCE_NAME' to the instance list in start-hive.sh"
echo "  3. Run: bash ~/hive/scripts/start-hive.sh"
