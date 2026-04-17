# Agent-friendly setup guide

This document is written so a Claude Code session can execute the setup
end-to-end. Steps are numbered, each has the exact command to run, and human
input points are marked clearly.

---

## Step 0. Sanity check

Before starting, confirm the host machine can run the hive:

    # macOS (Apple Silicon preferred)
    sw_vers
    brew --version

    # Linux
    cat /etc/os-release

    # Required on PATH
    which claude tmux python3 jq

Claude Code CLI install docs: https://docs.anthropic.com/en/docs/claude-code

Minimum RAM:
- 1–6 instances: 16 GB
- 7–12 instances: 24 GB
- 13–18 instances: 32 GB

---

## Step 1. Clone and enter the repo

    git clone https://github.com/markoinc/claude-code-hive.git ~/hive
    cd ~/hive

Set `HIVE_DIR` in your shell so every script picks it up:

    echo 'export HIVE_DIR=$HOME/hive' >> ~/.zshrc
    source ~/.zshrc

---

## Step 2. Create Discord bots (one per Claude Max subscription)

You need one Discord bot application per Claude Max subscription. For a
first-time setup, create a single bot labelled "a".

1. Go to https://discord.com/developers/applications
2. "New Application" → give it a name ("hive-a")
3. Bot tab → "Reset Token" → copy the token
4. Privileged Gateway Intents → enable **Message Content**, **Server Members**
5. OAuth2 → URL Generator → scopes `bot` + `applications.commands`, permission
   `Administrator`. Paste the URL in a browser, invite the bot to your
   Discord server.

**Human input required:** copy the bot token into `.env.a`:

    echo "DISCORD_BOT_TOKEN=<paste_here>" > ~/hive/.env.a
    chmod 600 ~/hive/.env.a

If you plan to run more than ~6 instances, repeat for bot "b" on a different
Claude Max subscription.

---

## Step 3. Collect the Discord IDs you'll need

Enable Discord Developer Mode (Settings → Advanced → Developer Mode). Then
right-click to copy:

- Your **user ID** (right-click your own name in any server) — this becomes
  `OWNER_DISCORD_ID`.
- Each **channel ID** you want a dedicated instance for.

Example list the agent can prompt the human for:

| Channel name | Channel ID | Bot label |
|--------------|-----------|-----------|
| #general     |           | a         |
| #projects    |           | a         |
| #sales       |           | b         |

---

## Step 4. Populate the registry

    cp ~/hive/config/instances.tsv.example ~/hive/config/instances.tsv
    $EDITOR ~/hive/config/instances.tsv

Replace every row with a real one using the pipe-delimited format:

    instance_name|config_dir|instance_base|channel_id|bot_label

Example:

    a-general|/Users/you/.hive-a|/Users/you/hive/instances|123456789012345678|a
    a-projects|/Users/you/.hive-a|/Users/you/hive/instances|234567890123456789|a
    b-sales|/Users/you/.hive-b|/Users/you/hive/instances|345678901234567890|b

---

## Step 5. Run the bootstrap

    bash ~/hive/scripts/bootstrap.sh

The bootstrap script will:
1. Verify prerequisites.
2. Install the Claude Code Discord plugin if missing.
3. Walk through `claude setup-token` once per bot label, writing long-lived
   OAuth tokens to `.hive-tokens`.
4. Create every instance directory (`instances/<name>/.claude/...`).
5. Generate `access.json`, `settings.json`, and a channel-specific `CLAUDE.md`
   from the templates.
6. Symlink `$CLAUDE_CONFIG_DIR/plugins` → `~/.claude/plugins` so all Claude
   accounts share the same plugin install.

It is safe to re-run; existing state is preserved.

---

## Step 6. Install global Claude Code settings

    # Render the example, substituting $HIVE_DIR
    sed "s|\$HIVE_DIR|$HOME/hive|g" ~/hive/config/settings.json.example \
      > ~/.claude/settings.json

If you're running two subscriptions, also copy to the alternate config dirs:

    cp ~/.claude/settings.json ~/.hive-a/settings.json
    cp ~/.claude/settings.json ~/.hive-b/settings.json

---

## Step 7. Launch the hive

    bash ~/hive/scripts/start-hive.sh

Check status:

    bash ~/hive/scripts/hive-status.sh

Attach to an instance to watch it live:

    tmux attach -t a-general
    # detach with Ctrl-b d

---

## Step 8. (Optional) Install the watchdog

    # Edit the plist to replace YOURUSER with your macOS username
    sed "s/YOURUSER/$(whoami)/g" \
      ~/hive/config/launchd/com.hive.watchdog.plist.example \
      > ~/Library/LaunchAgents/com.hive.watchdog.plist
    launchctl load -w ~/Library/LaunchAgents/com.hive.watchdog.plist

Logs: `tail -f /tmp/hive-watchdog.log`

---

## Step 9. (Optional) Memory backend

Skip this step unless you want cross-session semantic memory via mem0.

    docker compose up -d                 # boots Qdrant
    # mem0 runs via scripts/mem0_local_mcp.py (already referenced in settings)

---

## Step 10. (Optional) Voice transcription

    brew install whisper-cpp ffmpeg
    mkdir -p ~/models
    curl -L \
      https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q8_0.bin \
      -o ~/models/ggml-large-v3-turbo-q8_0.bin

The PostToolUse hook is already wired in `config/settings.json.example`.

---

## Verification checklist

After setup, an agent can confirm success with:

    # Every instance dir exists
    ls ~/hive/instances

    # Tokens file exists and has one var per bot label
    wc -l ~/hive/.hive-tokens

    # Plugin installed
    claude plugin list | grep discord@claude-plugins-official

    # Every instance is up
    bash ~/hive/scripts/hive-status.sh

    # Ping one bot in Discord — it should reply within a few seconds.

If any check fails, open `docs/TROUBLESHOOTING.md` and match the symptom.
