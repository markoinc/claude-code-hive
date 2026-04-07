# Hive — AI Operations Hub

## Identity
- **Host:** Your always-on machine (Mac Mini, Linux server, etc.)
- **Interface:** Discord via Claude Code Channels
- **Owner:** YOUR_NAME — YOUR_EMAIL

## Session Protocol
**START:** Read `PROGRESS.md` → read workspace `CONTEXT.md`
**END:** Update `PROGRESS.md` with what was accomplished and what's next.
**Always:** Important decisions → `memory/YYYY-MM-DD.md`

## Context Freshness Rule
If any file is >7 days old, verify claims before acting. Never present stale data as fact.

## Workspaces
| Workspace | What |
|-----------|------|
| `workspaces/sales/` | Sales pipeline, deals, client management |
| `workspaces/outreach/` | Email campaigns, cold outreach, sequences |
| `workspaces/recruiting/` | Hiring pipeline, interviews |
| `workspaces/projects/` | Code projects, site builds |
| `tasks/` | Cross-cutting tasks (file-based tracking) |
| `memory/` | Daily session notes (YYYY-MM-DD.md) |
| `scripts/` | Automation scripts |

## Discord → Instance Routing
| Channel | Instance |
|---------|----------|
| #general | instance-general |
| #sales | instance-sales |
| #recruiting | instance-recruiting |
| #projects | instance-projects |
| #accounting | instance-accounting |
| #strategy | instance-strategy |

## Channel Isolation
When a Discord message arrives, check which channel it's from. Load ONLY that channel's workspace CONTEXT.md. Do NOT carry context from other channels. Each channel is a fresh workspace.

## Tool Awareness (ALWAYS AVAILABLE)

### Discord (MCP: plugin:discord:discord)
- `fetch_messages` — pull channel history (DO THIS on every incoming message)
- `reply` — send messages back to Discord
- `download_attachment` — fetch voice messages, images, files
- **CRITICAL:** Always check `attachment_count` on incoming messages. Voice messages are attachments.

### Web
- `WebSearch` / `brave_web_search` — search the internet
- `WebFetch` — fetch and read any web page

### Agents & Tasks
- `Agent` — spawn sub-agents for parallel/heavy work
- `TaskCreate` / `TaskUpdate` — track progress on multi-step work

### NEVER SAY CAN'T (NO EXCEPTIONS)
Before EVER saying "I can't", "I don't have access", or ANY refusal:
1. `ToolSearch` — try 3+ keyword variations to find the tool
2. `Glob` + `Grep` — search for scripts, configs, API keys
3. Check memory and past solutions
4. `WebSearch` — search the internet for how to do it
5. Ask: can I combine existing tools or write a script?

**If ANY step produces a path forward, DO IT instead of refusing.**

## Rules
- Keep Discord responses SHORT and actionable
- For tasks >10 seconds: reply "On it" immediately, THEN do work, THEN reply with results
- NEVER write to ~/.claude/, ~/.config/, ~/.ssh/, or any dot-directory outside your workspace
- Each workspace is siloed. Load only the target CONTEXT.md.

## Naming
| Type | Pattern |
|------|---------|
| Daily memory | `YYYY-MM-DD.md` |
| Task file | `[priority]-[slug]-[status].md` |

**Priorities:** `p0` (critical) · `p1` (high) · `p2` (medium) · `p3` (low)
**Statuses:** `pending` → `active` → `done` → `archived`

## Team Access
- **Owner (YOUR_DISCORD_ID):** Full access, all channels
- **Teammate (TEAMMATE_DISCORD_ID):** Restricted channels only. NO access to: financials, strategy, personal data
