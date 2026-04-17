# Changelog

## v2.0 — 2026-04-17

Ten days of production hardening after the v1 release on April 7.

### Added
- **`scripts/setup-tokens.sh`** — generates long-lived `CLAUDE_CODE_OAUTH_TOKEN`
  values via `claude setup-token` (1-year expiry). Fixes the hourly OAuth
  refresh failures that took the hive offline daily from April 5-16.
- **`scripts/hive-config.sh`** — shared sourceable helper: loads the instance
  registry, resolves per-bot tokens, exposes `session_state` for runtime
  introspection. Every script now sources this instead of duplicating logic.
- **`scripts/discord-bot-watchdog.sh`** — runs every 5 minutes, detects
  zombie buns and missing tmux sessions, restarts with **exponential backoff**
  (1st immediate, 2nd +15min, 3rd +30min, 4th +60min, reset after 2h stable).
  Required because Discord Gateway rate-limits bot tokens after ~10 rapid
  reconnects ([claude-code #41964](https://github.com/anthropics/claude-code/issues/41964)).
- **`scripts/rotate-instance.sh`** — restart a single instance. Used by the
  watchdog and for manual recovery.
- **`scripts/bootstrap.sh`** — one-command first-time setup. Walks through
  prerequisites, plugin install, registry population, token generation, and
  instance directory creation.
- **`config/instances.tsv.example`** — declarative instance registry. One
  pipe-delimited row per instance; columns: name, config_dir, base, channel
  id, bot label. Replaces "edit the array in start-hive.sh."
- **`config/launchd/com.hive.watchdog.plist.example`** — ready-to-install
  launchd agent for the watchdog.
- **`docs/TROUBLESHOOTING.md`**, **`docs/SETUP.md`**, **`docs/ARCHITECTURE.md`** —
  all real failure modes, agent-runnable setup steps, architecture rationale.

### Changed
- **`start-hive.sh` rewritten:**
  - Creates tmux sessions empty, then `send-keys` the claude command. Inline
    args were causing claude ≥2.1.109 to exit under launchd (no TTY)
    ([claude-code #40726](https://github.com/anthropics/claude-code/issues/40726)).
  - Passes `CLAUDE_CONFIG_DIR` per instance so two Claude Max subscriptions
    can coexist without credential collisions.
  - Passes `CLAUDE_CODE_OAUTH_TOKEN` from `.hive-tokens` to avoid keychain
    refresh races.
  - `unset TMUX` so nested tmux doesn't refuse to start.
  - Staggers launches 3s each to avoid Discord rate-limits.
  - `--model sonnet` pinned so accidental opus invocations don't burn the
    Max sub.
  - Issues `/effort max` after startup so the model doesn't downshift.
  - Accepts filters: `start-hive.sh all`, `start-hive.sh a`,
    `start-hive.sh --only a-general,b-sales`.
- **`stop-hive.sh`** — accepts the same filter syntax as `start-hive.sh`.
  Targets instances from the registry by name or bot label.
- **`hive-status.sh`** — now shows per-instance bun PID, open websocket
  connections, and process age, not just up/down.
- **`add-channel.sh`** — appends to `config/instances.tsv` instead of asking
  the user to edit `start-hive.sh`. Generates `settings.json`, `access.json`,
  and `CLAUDE.md` from templates. Auto-creates the `CLAUDE_CONFIG_DIR` with
  a plugins symlink.
- **`config/instance-claude.md.example`** — explicit Conversation Continuity
  + Never-Say-Can't sections, clarified permission-prompt rules, added
  reminder to check `attachment_count` for voice messages.

### Fixed
- Instance directories and `.hive-tokens` now explicitly ignored in
  `.gitignore` so real tokens can't be committed.
- `.env.example` documents the full Discord bot creation flow (application →
  gateway intents → OAuth2 invite URL → permissions).

### Removed
- Hardcoded "Bot A / Bot B" arrays in `start-hive.sh`. The registry drives
  everything now.

---

## v1.0 — 2026-04-07

Initial release.
- Basic `start-hive.sh` / `stop-hive.sh` / `hive-status.sh`.
- `add-channel.sh` interactive instance creator.
- Session log + reflection + voice transcription hooks.
- mem0 MCP server.
- Docker Compose for Qdrant.
- README with architecture overview.
