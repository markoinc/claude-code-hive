# Architecture

The hive is a pattern for running many Claude Code sessions in parallel,
each dedicated to exactly one Discord channel, each with its own clean
context, and all sharing a common filesystem plus optional memory backend.

## Why not just run one Claude Code session?

The monolith has three failure modes the hive eliminates:
1. **Context bleed.** A monolith session sees every message across every
   channel. A long coding session in #projects eats the context window and
   starts making mistakes in #sales.
2. **Single point of failure.** One hung permission prompt, one rate-limit
   error, one flaky websocket — and every channel goes dark.
3. **No parallelism.** Claude Code Channels processes one message at a time.
   If an instance is mid-task, the next message to any channel queues behind
   it.

The hive solves all three by giving every channel its own Claude process,
with its own pty, tmux session, workspace, and `access.json` allowlist.

## Process layout

    Discord
      ├── #general      → tmux session `a-general`   → claude → bun (Discord plugin)
      ├── #projects     → tmux session `a-projects`  → claude → bun
      ├── #sales        → tmux session `b-sales`     → claude → bun
      └── ...

Each arrow is a separate OS process tree. Processes share the filesystem
(everything under `~/hive/`) but nothing in memory.

## Credential isolation — `CLAUDE_CONFIG_DIR`

Claude Code stores OAuth credentials per-user under `~/.claude/`. Two
subscriptions can't coexist there. The hive sets `CLAUDE_CONFIG_DIR` per
instance so each subscription has its own config tree:

    ~/.hive-a/ ← bot-a instances (Claude Max sub #1)
    ~/.hive-b/ ← bot-b instances (Claude Max sub #2)

Both directories symlink `plugins/` back to `~/.claude/plugins/` so the
Discord plugin only has to be installed once.

## Auth — why `claude setup-token`

Regular `claude login` OAuth tokens refresh every few hours. With many
concurrent sessions hitting the same keychain entry, the refresh races cause
401 errors that knock instances offline at random. `claude setup-token`
mints a one-year token passed via `CLAUDE_CODE_OAUTH_TOKEN`, bypassing the
keychain and the refresh dance entirely. Tokens are stored in `.hive-tokens`,
`chmod 600`, one per bot label.

## Channel isolation — `access.json` + `DISCORD_STATE_DIR`

Every instance's `.claude/channels/discord/access.json` locks the bot to one
channel ID and one allowlist of Discord user IDs:

    { "dmPolicy": "deny",
      "allowFrom": ["<your id>"],
      "groups": {
        "<channel id>": { "requireMention": false, "allowFrom": ["<your id>"] }
      } }

Even if the bot has access to more channels at the Discord permission level,
the plugin ignores everything outside `groups`.

`DISCORD_STATE_DIR` points the plugin's inbox + dedupe cache into the
instance directory so parallel instances never race on the same files.

## Process lifecycle

1. **Launch** — `start-hive.sh` iterates `config/instances.tsv`, staggers
   3s between launches to keep Discord Gateway happy, and auto-accepts the
   "Trust folder?" + "Bypass permissions?" prompts.
2. **Run** — each instance runs indefinitely. The Discord plugin (a bun
   process spawned by claude) holds an open websocket.
3. **Watchdog** — `discord-bot-watchdog.sh` runs every 5 minutes. It checks
   that (a) the tmux session exists, (b) a claude process is attached to its
   pty, (c) a bun child process is alive, (d) bun has at least one open
   Discord websocket, (e) the bun process isn't older than 18 hours. Failures
   trigger `rotate-instance.sh` with exponential backoff.
4. **Rotation** — `rotate-instance.sh <name>` kills the tmux session and
   re-launches exactly that instance.

## Memory layers

| Layer | Source | Persistence | Lookup |
|-------|--------|-------------|--------|
| Channel history | Discord `fetch_messages` | Remote, ~infinite | Exact, last N |
| Session log | `scripts/log-conversation.sh` (Stop hook) | `session-logs/` | grep |
| Reflections | `scripts/hook-session-reflect.sh` | `memory/reflections/` | grep / Obsidian |
| Semantic memory | mem0 MCP (optional) | Qdrant vectors | Semantic search |
| Daily notes | Instance writes | `memory/YYYY-MM-DD.md` | grep / Obsidian |

Reflections run heuristics (no LLM calls) against the session transcript to
extract decisions, financial amounts, file paths, and blockers. They're fast
(< 1s) and don't add token cost.

## File layout

    ~/hive/
      README.md
      CLAUDE.md                          # root instructions, loaded by every instance
      PROGRESS.md                        # rolling status (human-editable)
      docs/
        SETUP.md
        TROUBLESHOOTING.md
        ARCHITECTURE.md                  # this file
      config/
        instances.tsv.example            # registry schema + sample rows
        instance-claude.md.example       # per-instance CLAUDE.md template
        settings.json.example            # global Claude Code settings
        settings.json.instance.example   # per-instance permissions
        access.json.example
        launchd/
          com.hive.watchdog.plist.example
      scripts/
        bootstrap.sh                     # first-time setup
        hive-config.sh                   # shared helpers (sourced)
        start-hive.sh
        stop-hive.sh
        hive-status.sh
        rotate-instance.sh
        discord-bot-watchdog.sh
        setup-tokens.sh                  # generate CLAUDE_CODE_OAUTH_TOKEN per bot
        add-channel.sh                   # add a new instance after setup
        log-conversation.sh              # Stop hook
        hook-session-reflect.sh          # Stop hook
        hook-voice-transcribe.sh         # PostToolUse hook
        transcribe-voice.sh
        housekeeping.sh
      mcp/
        mem0_local_mcp.py                # optional semantic memory MCP
      instances/                         # runtime (ignored by git)
        a-general/.claude/channels/discord/{access.json,inbox/,.env}
        a-general/CLAUDE.md
        ...
      workspaces/                        # per-instance scratch (mostly git-ignored)
      memory/                            # daily notes, reflections
      session-logs/                      # every session transcript (Stop hook)
      .env.a                             # bot token for label "a" (gitignored)
      .env.b
      .hive-tokens                       # long-lived OAuth tokens (gitignored, chmod 600)

## Trade-offs

- **Cost.** N instances = N concurrent Claude Max sessions against their
  respective subscriptions. Budget for the Max subs, not the Discord bots
  (those are free).
- **Operational overhead.** Per-instance `CLAUDE.md` and `access.json` is
  more files to maintain than a monolith. The template + `add-channel.sh`
  amortize this.
- **No cross-channel awareness by default.** If you want an instance to
  reference another channel's workspace, you have to say so explicitly in
  that instance's `CLAUDE.md` (or the user can point at the other file in
  Discord).
- **Not Linux-first.** The tmux + launchd patterns target macOS. Linux works
  if you swap launchd for systemd user units.
