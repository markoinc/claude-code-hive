# Claude Code Hive

**Run 12+ Claude Code instances as a Discord-powered AI operations team on a single machine.**

Each Discord channel gets its own dedicated Claude Code instance with isolated context, shared persistent memory, voice transcription, and automatic session reflection. Built on Mac Mini M4 but works on any always-on machine.

## What This Is

A production-tested architecture for running multiple Claude Code instances in parallel, each handling a different Discord channel. Think of it as a team of AI agents, each specialized to a domain, all sharing a common memory layer.

**Built and battle-tested by [Kurios Brand](https://kuriosbrand.com) running 12 instances 24/7 since March 2026.**

## Architecture

```
Discord Server
├── #general ──────→ instance-general (Claude Code in tmux)
├── #sales ────────→ instance-sales
├── #recruiting ───→ instance-recruiting
├── #accounting ───→ instance-accounting
├── #projects ─────→ instance-projects
└── #strategy ─────→ instance-strategy
        │
        ├── Each instance has its own CLAUDE.md, workspace, and channel lock
        ├── All share: mem0 (semantic memory), Obsidian vault, file system
        └── Hooks: voice transcription, session reflection, conversation continuity
```

## Features

- **Channel Isolation** — Each instance only sees its own Discord channel via `access.json`
- **Shared Persistent Memory** — mem0 (Qdrant vectors) gives all instances semantic search across past conversations
- **Voice Messages** — Auto-transcribed via whisper.cpp with Metal GPU acceleration
- **Session Reflection** — End-of-session hook extracts key facts, decisions, and outcomes into memory
- **Conversation Continuity** — Instances fetch recent channel history on every message (no more "I forgot what we just discussed")
- **Never-Say-Can't Rule** — Instances must exhaust all tool options before refusing a request
- **File-Based Task Management** — No database needed. Filename = priority + status
- **Obsidian Integration** — All memory files visible in Obsidian's graph view + semantic search via Smart Connections
- **Weekly Housekeeping** — Automated memory cleanup: dedup, decay, health reports
- **Multi-Bot Support** — Split instances across multiple Discord bots (and Claude Max subscriptions) for rate limit management
- **GitHub Backup** — Full workspace state pushed to private repo for recovery and team access

## Quick Start

### Prerequisites

- Mac (Apple Silicon recommended) or Linux machine (always-on)
- [Claude Code CLI](https://docs.anthropic.com/en/docs/claude-code) installed
- Claude Max subscription (1 per 6 instances recommended)
- Discord bot token ([create one here](https://discord.com/developers/applications))
- Docker (for mem0 memory backend)
- Homebrew (macOS): `brew install tmux ffmpeg whisper-cpp`

### 1. Clone and Configure

```bash
git clone https://github.com/YOUR_USERNAME/hive-template.git ~/hive
cd ~/hive
cp .env.example .env
# Edit .env with your bot token and paths
```

### 2. Set Up Memory Backend

```bash
# Start Qdrant (vector database)
docker run -d --name hive-qdrant -p 6333:6333 \
  -v qdrant_data:/qdrant/storage --restart unless-stopped qdrant/qdrant

# Start mem0 (memory API)
docker run -d --name hive-mem0 -p 8420:8420 \
  --restart unless-stopped hive-mem0-local
# Or use the provided docker-compose.yml:
docker compose up -d
```

### 3. Download Whisper Model

```bash
mkdir -p ~/models
curl -LO https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q8_0.bin \
  -o ~/models/ggml-large-v3-turbo-q8_0.bin
```

### 4. Create Your First Instance

```bash
bash scripts/add-channel.sh
# Follow the prompts: channel name, channel ID, workspace purpose
```

### 5. Configure Claude Code

Copy `config/settings.json.example` to `~/.claude/settings.json` and update paths.

### 6. Launch the Hive

```bash
bash scripts/start-hive.sh
```

## Directory Structure

```
~/hive/
├── CLAUDE.md                          # Root instructions (loaded by all instances)
├── PROGRESS.md                        # Current operational state
├── instances/
│   ├── instance-general/
│   │   ├── CLAUDE.md                  # Channel-specific instructions
│   │   └── .claude/
│   │       ├── channels/discord/
│   │       │   ├── .env               # DISCORD_BOT_TOKEN=...
│   │       │   ├── access.json        # Channel allowlist
│   │       │   └── inbox/             # Downloaded attachments
│   │       └── settings.json          # Instance permissions
│   ├── instance-sales/
│   └── ...
├── memory/
│   ├── YYYY-MM-DD.md                  # Daily session notes
│   ├── reflections/                   # Auto-generated session reflections
│   └── housekeeping/                  # Weekly maintenance reports
├── tasks/
│   ├── CONTEXT.md                     # Task system documentation
│   └── p1-example-task-pending.md     # Priority + status in filename
├── scripts/
│   ├── start-hive.sh                  # Launch all instances
│   ├── stop-hive.sh                   # Kill all instances
│   ├── hive-status.sh                 # Check what's running
│   ├── add-channel.sh                 # Add new channel/instance
│   ├── transcribe-voice.sh            # Voice → text via whisper.cpp
│   ├── hook-voice-transcribe.sh       # PostToolUse hook for auto-transcription
│   ├── hook-session-reflect.sh        # PostStop hook for memory extraction
│   └── housekeeping.sh               # Weekly memory cleanup
├── mcp/
│   ├── mem0_local_mcp.py             # Shared memory MCP server
│   └── supermemory_mcp.py            # Cloud memory MCP (optional)
├── config/
│   ├── settings.json.example         # Claude Code global settings template
│   ├── access.json.example           # Discord channel access template
│   └── instance-claude.md.example    # Instance CLAUDE.md template
├── workspaces/
│   ├── sales/CONTEXT.md              # Per-workspace context
│   ├── recruiting/CONTEXT.md
│   └── ...
└── .gitignore
```

## Configuration Deep Dive

### Channel Isolation (`access.json`)

Each instance has an `access.json` that locks it to one Discord channel:

```json
{
  "dmPolicy": "deny",
  "allowFrom": ["YOUR_DISCORD_USER_ID"],
  "groups": {
    "DISCORD_CHANNEL_ID": {
      "requireMention": false,
      "allowFrom": ["YOUR_DISCORD_USER_ID", "TEAMMATE_DISCORD_ID"]
    }
  },
  "pending": {}
}
```

### Instance CLAUDE.md

Each instance gets channel-specific instructions:

```markdown
# Hive — instance-sales

## Identity
You handle ONLY the **#sales** Discord channel.

## Your Workspace
Primary data: ~/hive/workspaces/sales/
Shared data: ~/hive/shared/

## Conversation Continuity (CRITICAL)
On EVERY incoming Discord message, BEFORE responding:
1. Use `fetch_messages` to pull the last 15 messages from the channel
2. Read them to understand the conversation thread
3. NEVER say "I don't have memory between sessions"

## Shared Memory (mem0)
Search memory before responding to context questions.
Store key facts after completing work.

## Session Reflection (Auto)
A hook runs at end of each session extracting key facts to mem0.
```

### Global Settings (`~/.claude/settings.json`)

```json
{
  "hooks": {
    "Stop": [{
      "hooks": [
        { "type": "command", "command": "bash ~/hive/scripts/hook-session-reflect.sh", "timeout": 30 }
      ]
    }],
    "PostToolUse": [{
      "matcher": "download_attachment",
      "hooks": [
        { "type": "command", "command": "bash ~/hive/scripts/hook-voice-transcribe.sh", "timeout": 120 }
      ]
    }]
  },
  "mcpServers": {
    "mem0": {
      "command": "python3",
      "args": ["~/hive/mcp/mem0_local_mcp.py"],
      "env": { "MEM0_URL": "http://localhost:8420" }
    },
    "obsidian": {
      "command": "npx",
      "args": ["mcp-remote", "http://localhost:22360/sse"],
      "env": {}
    }
  },
  "enabledPlugins": { "discord@claude-plugins-official": true },
  "channelsEnabled": true
}
```

## Memory Stack

The hive uses a 4-layer memory system:

| Layer | What | Persistence | Search |
|-------|------|-------------|--------|
| **Channel History** | Last 15 Discord messages | Per-turn | Exact (fetch_messages) |
| **mem0** | Key facts, decisions, outcomes | Permanent (Qdrant vectors) | Semantic |
| **Daily Notes** | Session summaries | Files (memory/YYYY-MM-DD.md) | Grep/Obsidian |
| **Reflections** | Auto-extracted patterns | Files (memory/reflections/) | Obsidian Smart Connections |

### How Memory Flows

1. **During session:** Instance fetches channel history + searches mem0 for context
2. **After session:** Reflection hook extracts facts → stores in mem0 + writes to reflections/
3. **Weekly:** Housekeeping script deduplicates, flags stale memories, generates report
4. **Obsidian:** All memory files visible in graph view with semantic search

## Task Management

Tasks are files. No database needed.

**Format:** `tasks/[priority]-[slug]-[status].md`

**Priorities:** `p0` (critical) | `p1` (high) | `p2` (medium) | `p3` (low)

**Statuses:** `pending` → `active` → `done` → `archived`

```bash
# Example task files
tasks/p0-fix-webhook-active.md
tasks/p1-build-report-pending.md
tasks/p2-update-docs-done.md
```

Each workspace can have its own `tasks/` folder. Cross-cutting tasks go in root `tasks/`.

## Smart Behaviors

### Never-Say-Can't Rule

Before ANY refusal, instances must:
1. `ToolSearch` — try 3+ keyword variations
2. `Glob` + `Grep` — search for scripts, configs, API keys
3. Check memory and past solutions
4. `WebSearch` — look for how to do it
5. Ask: can I combine existing tools or write a script?

Only after ALL steps fail may the instance explain what it tried.

### Voice Transcription

Voice messages (.ogg) are auto-transcribed via whisper.cpp:
- Metal GPU acceleration on Apple Silicon (~2-3 seconds per message)
- PostToolUse hook fires after `download_attachment`
- Transcript injected into conversation context
- Sidecar .txt files prevent re-transcription

### Session Reflection

PostStop hook mines each conversation for:
- Decisions and approvals
- Financial facts and amounts
- Client/person mentions with context
- Files created or modified
- Task outcomes
- Blockers and issues

Quality gate: max 10 facts per session, pattern-matched to avoid noise.

## Multi-Bot Setup

For teams or high-volume use, split instances across multiple Discord bots:

```bash
# Bot A handles channels 1-6
# Bot B handles channels 7-12
# Each bot uses a separate Claude Max subscription
```

The `start-hive.sh` script passes `DISCORD_BOT_TOKEN` per-instance:

```bash
DISCORD_BOT_TOKEN=$BOT_A_TOKEN DISCORD_STATE_DIR=$DIR \
  claude --dangerously-skip-permissions --channels 'plugin:discord@claude-plugins-official'
```

## Access Control

Control who can talk to which instance:

```json
// access.json — allow specific users per channel
{
  "groups": {
    "CHANNEL_ID": {
      "allowFrom": ["OWNER_ID", "TEAMMATE_ID"]
    }
  }
}
```

```markdown
<!-- CLAUDE.md — restrict what info is shared -->
## Team Access
- **Owner:** Full access to everything
- **Teammate:** NO access to: financials, strategy, personal data
```

## Scaling

| Instances | Claude Max Subs | RAM (Apple Silicon) | Notes |
|-----------|----------------|---------------------|-------|
| 1-6 | 1 | ~8GB | Comfortable on 16GB machine |
| 7-12 | 2 | ~12GB | Recommended: 24GB+ machine |
| 13-18 | 3 | ~16GB | 32GB recommended |

Each instance uses ~300MB RAM at idle, ~500MB when active. MCP servers add ~100-200MB each.

## Recovery

If the machine goes down:

1. `git clone` restores all workspace data, configs, and memory
2. Recreate `.env` files with bot tokens
3. `docker compose up -d` restarts memory backend
4. `bash scripts/start-hive.sh` brings all instances online

## Credits

- Architecture inspired by [Jake Van Clief's](https://github.com/RinDig) Claude Code framework (files as database, workspace isolation, CLAUDE.md patterns)
- Memory patterns from [COG](https://github.com/marciopuga/cog), [claude-memory-skill](https://github.com/SomeStay07/claude-memory-skill), and [mem0](https://github.com/elvismdev/mem0-mcp-selfhosted)
- Voice transcription via [whisper.cpp](https://github.com/ggml-org/whisper.cpp)
- Obsidian bridge via [obsidian-claude-code-mcp](https://github.com/iansinnott/obsidian-claude-code-mcp)

## License

MIT
