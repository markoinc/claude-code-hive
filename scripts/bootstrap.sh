#!/bin/bash
# bootstrap.sh — First-time setup for a fresh clone of claude-code-hive.
#
# Walks the user through:
#   1. Check prerequisites (tmux, claude CLI, Python 3, optional docker + whisper)
#   2. Install the Discord + Codex Claude Code plugins
#   3. Populate config/instances.tsv interactively (or from template)
#   4. Prompt for Discord bot tokens → write .env.<bot_label>
#   5. Run scripts/setup-tokens.sh to mint long-lived Claude OAuth tokens
#   6. Create per-instance directories with access.json + CLAUDE.md + settings.json
#   7. Optionally install launchd plists for the watchdog
#
# Usage: bash scripts/bootstrap.sh
#
# Re-running is safe: each step checks for existing state and skips if present.

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HIVE_DIR="${HIVE_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export HIVE_DIR

say() { printf "\n\033[1;36m==>\033[0m %s\n" "$*"; }
warn() { printf "\n\033[1;33m[warn]\033[0m %s\n" "$*"; }
fail() { printf "\n\033[1;31m[fail]\033[0m %s\n" "$*"; exit 1; }

# ---------- Step 1: Prerequisites ----------
say "Step 1/7 — Checking prerequisites"

need() {
  command -v "$1" >/dev/null 2>&1 || fail "Missing required command: $1. $2"
}
nicetohave() {
  if command -v "$1" >/dev/null 2>&1; then
    echo "  ✓ $1"
  else
    echo "  ○ $1 (optional) — $2"
  fi
}

need claude  "Install from https://docs.anthropic.com/en/docs/claude-code"
need tmux    "brew install tmux  (or apt install tmux)"
need python3 "brew install python  (or apt install python3)"
need jq      "brew install jq"
echo "  ✓ claude  ✓ tmux  ✓ python3  ✓ jq"
nicetohave docker       "needed for the mem0 memory backend"
nicetohave whisper-cli  "needed for voice transcription (brew install whisper-cpp)"
nicetohave ffmpeg       "needed for voice transcription (brew install ffmpeg)"

# ---------- Step 2: Install plugins ----------
say "Step 2/7 — Installing Claude Code plugins"
if claude plugin list 2>/dev/null | grep -q "discord@claude-plugins-official"; then
  echo "  ✓ discord plugin already installed"
else
  claude plugin install discord@claude-plugins-official || warn "Plugin install failed — install manually later"
fi

# ---------- Step 3: Populate registry ----------
say "Step 3/7 — Instance registry"
REGISTRY="$HIVE_DIR/config/instances.tsv"
if [ -f "$REGISTRY" ]; then
  echo "  ✓ $REGISTRY exists"
else
  echo "  No registry yet. Copying the example so you can edit it."
  cp "$HIVE_DIR/config/instances.tsv.example" "$REGISTRY"
  echo
  echo "  >>> Edit $REGISTRY now with your real channel IDs, config dirs, and bot labels."
  echo "  >>> Then re-run this bootstrap script."
  echo
  read -r -p "Open the file in \$EDITOR now? [Y/n] " yn
  if [ "${yn:-y}" != "n" ] && [ "${yn:-y}" != "N" ]; then
    "${EDITOR:-vi}" "$REGISTRY"
  else
    exit 0
  fi
fi

# Re-source now that registry exists
# shellcheck source=/dev/null
source "$SCRIPT_DIR/hive-config.sh"

# ---------- Step 4: Bot tokens ----------
say "Step 4/7 — Discord bot tokens"
UNIQUE_LABELS="$(while IFS= read -r line; do
  [ -z "$line" ] && continue
  parse_line "$line"
  echo "$bot_label"
done <<< "$HIVE" | sort -u)"

for label in $UNIQUE_LABELS; do
  env_file="$HIVE_DIR/.env.$label"
  if [ -f "$env_file" ] && grep -q '^DISCORD_BOT_TOKEN=' "$env_file"; then
    echo "  ✓ $env_file already has a token"
    continue
  fi
  echo
  echo "  Paste the Discord bot token for bot '$label'."
  echo "  (Create one at https://discord.com/developers/applications → Bot → Reset Token)"
  read -r -s -p "  DISCORD_BOT_TOKEN for $label: " token
  echo
  [ -z "$token" ] && { warn "Empty token — skipping $label"; continue; }
  echo "DISCORD_BOT_TOKEN=$token" > "$env_file"
  chmod 600 "$env_file"
  echo "  saved → $env_file"
done

# ---------- Step 5: Claude OAuth tokens ----------
say "Step 5/7 — Long-lived Claude OAuth tokens"
if [ -f "$HIVE_TOKENS_FILE" ] && [ -s "$HIVE_TOKENS_FILE" ]; then
  echo "  ✓ $HIVE_TOKENS_FILE exists (run scripts/setup-tokens.sh manually to add more)"
else
  echo "  Running scripts/setup-tokens.sh — this will open \`claude setup-token\` once per bot label."
  bash "$SCRIPT_DIR/setup-tokens.sh"
fi

# ---------- Step 6: Create instance directories ----------
say "Step 6/7 — Creating instance directories"
while IFS= read -r line; do
  [ -z "$line" ] && continue
  parse_line "$line"
  instance_dir="$inst_base/$instance"
  if [ -d "$instance_dir" ]; then
    echo "  ✓ $instance already exists — skipping"
    continue
  fi
  mkdir -p "$instance_dir/.claude/channels/discord/inbox"

  # Build access.json allowlist from the OWNER_DISCORD_ID env var (or prompt)
  if [ -z "${OWNER_DISCORD_ID:-}" ]; then
    read -r -p "  Your Discord user ID (for access.json): " OWNER_DISCORD_ID
    export OWNER_DISCORD_ID
  fi

  cat > "$instance_dir/.claude/channels/discord/access.json" <<EOF
{
  "dmPolicy": "deny",
  "allowFrom": ["$OWNER_DISCORD_ID"],
  "groups": {
    "$channel_id": {
      "requireMention": false,
      "allowFrom": ["$OWNER_DISCORD_ID"]
    }
  },
  "pending": {}
}
EOF

  cp "$HIVE_DIR/config/settings.json.instance.example" "$instance_dir/.claude/settings.json"

  # Render CLAUDE.md from the template, swapping $INSTANCE / $CHANNEL_ID
  sed \
    -e "s|__INSTANCE__|$instance|g" \
    -e "s|__CHANNEL_ID__|$channel_id|g" \
    -e "s|__BOT_LABEL__|$bot_label|g" \
    "$HIVE_DIR/config/instance-claude.md.example" > "$instance_dir/CLAUDE.md"

  # Ensure the instance's CLAUDE_CONFIG_DIR exists and has a plugins symlink
  mkdir -p "$config_dir"
  if [ ! -e "$config_dir/plugins" ]; then
    ln -s "$HOME/.claude/plugins" "$config_dir/plugins" 2>/dev/null || true
  fi
  echo "  + $instance ($channel_id, bot=$bot_label, config=$config_dir)"
done <<< "$HIVE"

# ---------- Step 7: launchd (optional) ----------
say "Step 7/7 — Watchdog (optional)"
echo "  To auto-restart zombie bots every 5 minutes, install the launchd plist:"
echo "    cp $HIVE_DIR/config/launchd/com.hive.watchdog.plist.example \\"
echo "       ~/Library/LaunchAgents/com.hive.watchdog.plist"
echo "    launchctl load -w ~/Library/LaunchAgents/com.hive.watchdog.plist"

say "Bootstrap complete."
echo
echo "Next:"
echo "  1. Review ~/hive/CLAUDE.md and workspace CONTEXT.md files"
echo "  2. Start the hive:    bash scripts/start-hive.sh"
echo "  3. Check status:      bash scripts/hive-status.sh"
echo "  4. Read docs:         $HIVE_DIR/docs/TROUBLESHOOTING.md"
