# Claude Code Hive

**Run 12+ Claude Code instances as a Discord-powered AI operations team on one
always-on machine.** Each Discord channel gets its own dedicated Claude Code
instance with isolated context, shared persistent memory, voice transcription,
and automatic session reflection.

Battle-tested by [Kurios Brand](https://kuriosbrand.com) running 16 instances
24/7 since March 2026. Every script in this repo is hardened against a real
bug we hit in production — see `docs/CHANGELOG.md` for v1 → v2 learnings.

## Why this exists

Running one Claude Code session across many channels fails three ways:
1. **Context bleed** — a long session in #projects leaks into #sales.
2. **Single point of failure** — one hung prompt kills every channel.
3. **Serial execution** — messages queue behind whatever's running.

The hive puts one Claude Code process per channel, with per-process credential
isolation, an allowlist-locked Discord plugin, and a watchdog that restarts
zombies with exponential backoff. It's the pattern, hardened.

## ⚠️ Security model — read before exposing the bot

Each instance launches with `claude --dangerously-skip-permissions` and a
`PermissionRequest` hook hardcoded to `"allow"` for `Edit`, `Write`, and
`Bash`. **The Discord allowlist in `access.json` is the only thing between an
inbound message and arbitrary code execution as your user.** Misconfigure it
and anyone who can DM the bot has shell.

`scripts/start-hive.sh` refuses to launch an instance whose `access.json`:

- is missing or invalid JSON,
- has `dmPolicy` other than `"deny"`,
- has an empty `allowFrom`, or
- still contains the `"YOUR_DISCORD_USER_ID"` placeholder.

**Do not turn this guard off.** If you fork, keep it. If you share the bot's
invite link, treat the bot like a logged-in shell session for everyone on the
allowlist.

## Quick start — give this repo to Claude Code

If you want Claude Code itself to set up the hive on a fresh machine, point it
at `docs/SETUP.md`. Every step has the exact commands, the prerequisites, and
the places a human has to paste a token. A competent agent can run it
end-to-end in ~10 minutes plus token-generation wait time.

## Quick start — manual

```bash
# 1. Clone
git clone https://github.com/markoinc/claude-code-hive.git ~/hive
cd ~/hive
export HIVE_DIR=$HOME/hive

# 2. Put each Discord bot token in its own file (.env.<bot_label>)
#    Create bots at https://discord.com/developers/applications
echo "DISCORD_BOT_TOKEN=paste_here" > .env.a

# 3. Write your registry (one line per Discord channel)
cp config/instances.tsv.example config/instances.tsv
$EDITOR config/instances.tsv

# 4. Run the bootstrap — installs plugin, mints OAuth tokens, creates
#    per-instance directories + access.json + CLAUDE.md from templates
bash scripts/bootstrap.sh

# 5. Launch
bash scripts/start-hive.sh

# 6. Check status
bash scripts/hive-status.sh
```

Full details: **`docs/SETUP.md`**.
Troubleshooting every failure mode we've hit: **`docs/TROUBLESHOOTING.md`**.

## What you get

| Feature | File | Notes |
|---------|------|-------|
| One Claude Code per channel | `scripts/start-hive.sh` | tmux-hosted, allowlist-locked |
| Multi-subscription support | `CLAUDE_CONFIG_DIR` per instance | Run 12+ instances across 2 Claude Max accounts |
| 1-year OAuth tokens | `scripts/setup-tokens.sh` | No more hourly re-auth outages |
| Watchdog with backoff | `scripts/discord-bot-watchdog.sh` | Discord rate-limit safe |
| Voice transcription | `scripts/hook-voice-transcribe.sh` | whisper.cpp + Metal |
| Session reflection | `scripts/hook-session-reflect.sh` | Facts → mem0 + Obsidian |
| Shared semantic memory | `mcp/mem0_local_mcp.py` | Qdrant-backed (optional) |
| Conversation log | `scripts/log-conversation.sh` | Grep-able session-logs/ |
| Channel access control | `access.json` | DM deny + per-user allowlist |
| Declarative registry | `config/instances.tsv` | Add/remove channels in one file |

## Architecture (overview)

```
Discord
  ├── #general  ──→ tmux session `a-general`  → claude → bun  (uses ~/.hive-a)
  ├── #projects ──→ tmux session `a-projects` → claude → bun  (uses ~/.hive-a)
  ├── #sales    ──→ tmux session `b-sales`    → claude → bun  (uses ~/.hive-b)
  └── ...
                       │
                       ├── Each instance: own CLAUDE.md, workspace, access.json
                       ├── All share:     ~/hive/ filesystem + mem0 + Obsidian
                       └── Hooks:         voice transcription, session reflection
```

Full architecture and trade-offs: **`docs/ARCHITECTURE.md`**.

## Scaling guidance

| Instances | Claude Max subs | RAM (Apple Silicon) |
|-----------|-----------------|---------------------|
| 1–6       | 1               | 16 GB |
| 7–12      | 2               | 24 GB |
| 13–18     | 3               | 32 GB |

Each instance uses ~300 MB at idle, ~500 MB active. MCP servers add
~100-200 MB each.

## Core scripts

| Script | Purpose |
|--------|---------|
| `scripts/bootstrap.sh` | First-time setup — prereq check, plugin install, token minting, instance directory creation |
| `scripts/start-hive.sh` | Launch all instances (or filter by bot label or specific names) |
| `scripts/stop-hive.sh` | Stop all instances (or filter) |
| `scripts/hive-status.sh` | Per-instance runtime state (claude pid, bun pid, open websockets, age) |
| `scripts/rotate-instance.sh` | Kill + relaunch one instance |
| `scripts/discord-bot-watchdog.sh` | Zombie recovery with exponential backoff |
| `scripts/setup-tokens.sh` | Generate long-lived `CLAUDE_CODE_OAUTH_TOKEN` per bot |
| `scripts/add-channel.sh` | Add a new channel (appends to registry, generates files) |

## Config

| File | Purpose |
|------|---------|
| `config/instances.tsv` | The registry. One line per instance. (Copy from `.example`.) |
| `.env.<bot_label>` | Discord bot token per bot. Git-ignored. |
| `.hive-tokens` | Long-lived Claude OAuth tokens. `chmod 600`, git-ignored. |
| `config/instance-claude.md.example` | Per-instance CLAUDE.md template |
| `config/settings.json.example` | Global Claude Code settings (hooks + MCP) |
| `config/settings.json.instance.example` | Per-instance permissions |
| `config/launchd/com.hive.watchdog.plist.example` | launchd agent for the watchdog |

## Memory stack (optional)

| Layer | Where | Search |
|-------|-------|--------|
| Channel history | Discord (via `fetch_messages`) | Exact, last N |
| Session logs | `session-logs/YYYY-MM-DD_xxx.md` | Grep |
| Daily notes | `memory/YYYY-MM-DD.md` | Grep / Obsidian |
| Reflections | `memory/reflections/` | Grep / Obsidian |
| Semantic memory | Qdrant + mem0 MCP | Vector search |

Docker Compose boots Qdrant; `mcp/mem0_local_mcp.py` exposes it to Claude.

## Credits

- Architecture inspired by [Jake Van Clief's](https://github.com/RinDig)
  Claude Code framework (files-as-database, workspace isolation, CLAUDE.md
  patterns).
- Memory patterns from [mem0](https://github.com/mem0ai/mem0).
- Voice transcription via [whisper.cpp](https://github.com/ggml-org/whisper.cpp).
- Obsidian bridge via
  [obsidian-claude-code-mcp](https://github.com/iansinnott/obsidian-claude-code-mcp).

## License

MIT
