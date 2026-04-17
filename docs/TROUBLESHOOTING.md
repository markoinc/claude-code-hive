# Troubleshooting — every failure mode we've actually hit in production

Every item below is a real break we debugged while running 16 Claude Code
instances 24/7. Read top-to-bottom before opening an issue.

---

## 1. Hive silently stops responding after a few hours

**Symptom.** Instances stay alive in tmux, but Discord messages go unanswered.
`tmux capture-pane -t <instance> -p | tail` shows a login prompt or a generic
401 error.

**Root cause.** Regular `claude login` OAuth tokens expire every few hours.
With many concurrent sessions sharing one keychain entry, token-refresh races
produce 401s that kill the session.

**Fix.** Use long-lived OAuth tokens minted by `claude setup-token` instead.
They last 1 year and bypass the keychain entirely. The bundled
`scripts/setup-tokens.sh` walks you through it.

    bash scripts/setup-tokens.sh
    # then restart the hive
    bash scripts/stop-hive.sh && bash scripts/start-hive.sh

**Trade-off.** `setup-token` tokens can't use `/login`-only features like
Remote Control or `claude usage` reporting. Hive bots don't need those.

---

## 2. Rate-limit cascade: one bot chokes the entire Claude subscription

**Symptom.** All instances on the same Claude Max suddenly go dark for 30-60
minutes. Individual `tmux capture-pane` shows `rate_limit_error`.

**Root cause.** Claude Max rate limits apply per subscription. Running 10+
concurrent sessions on one account trips the daily cap and takes every
instance offline until it resets.

**Fix.** Split instances across two (or more) Claude Max subscriptions. Each
subscription gets its own `$CLAUDE_CONFIG_DIR`.

    # Bot A instances → ~/.hive-a
    # Bot B instances → ~/.hive-b

Edit `config/instances.tsv` and put a different `config_dir` on each row. Run
`scripts/setup-tokens.sh` to mint one OAuth token per subscription. The launch
script passes `CLAUDE_CONFIG_DIR` per-instance, so the two accounts never see
each other's credentials.

**Capacity rule of thumb** — one Claude Max comfortably runs 6-8 concurrent
sessions. Past that, add a subscription.

---

## 3. Discord Gateway rate-limits a bot token

**Symptom.** Instance logs fill with "Shard resumed" followed by "websocket
closed with code 4004" and the bot goes offline for hours.

**Root cause.** Discord rate-limits bot tokens after ~10 rapid Gateway
reconnects. A crash loop trips this instantly.
([claude-code issue #41964](https://github.com/anthropics/claude-code/issues/41964))

**Fix.** Use the bundled watchdog (`scripts/discord-bot-watchdog.sh`) —
it implements exponential backoff (1st restart immediate, 2nd after 15min,
3rd after 30min, 4th+ after 60min) and resets the counter after 2h of
stability.

    # One-shot run
    bash scripts/discord-bot-watchdog.sh

    # Install as a launchd agent (every 5 min)
    cp config/launchd/com.hive.watchdog.plist.example \
       ~/Library/LaunchAgents/com.hive.watchdog.plist
    # edit YOURUSER → your username, then:
    launchctl load -w ~/Library/LaunchAgents/com.hive.watchdog.plist

**If you're already rate-limited** — wait ~6 hours. Manually rotating will not
fix a token-level ban.

---

## 4. Instance starts but claude CLI immediately exits under launchd

**Symptom.** `tmux capture-pane -t <instance> -p` shows a shell prompt with
no claude output. The claude command appears to have exited instantly.

**Root cause.** `claude` ≥ 2.1.109 refuses to start without a real TTY, and
passing the command as inline arguments to `tmux new-session` under launchd
produces a socket instead of a PTY.
([claude-code issue #40726](https://github.com/anthropics/claude-code/issues/40726))

**Fix.** Always create the tmux session first, then `send-keys` the command.
`start-hive.sh` already does this — if you've written a custom wrapper, mirror
the pattern:

    tmux new-session -d -s "$name"
    sleep 1
    tmux send-keys -t "$name" "cd $dir && ... claude ..." Enter

---

## 5. "tmux server on ... exited" when running from inside tmux

**Symptom.** `start-hive.sh` fails with "sessions should be nested with care".

**Fix.** The launch scripts `unset TMUX` before calling `tmux new-session`. If
your shell or automation sets `TMUX` explicitly, add the same guard:

    unset TMUX 2>/dev/null || true

---

## 6. Channel shows the bot "typing" but never replies

**Symptom.** Bot presence is green, typing indicator appears, then nothing.

**Likely causes.**
- Permission prompt hanging the session. Even with
  `--dangerously-skip-permissions`, writes into `~/.claude/`, `~/.config/`,
  or `~/.ssh/` still prompt. Check `tmux capture-pane -t <instance>` for a
  stuck prompt — approve it manually, then keep the instance out of those
  directories (see the instance CLAUDE.md rules).
- Long-running tool invocation. Channels runs one session at a time; a big
  script or agent job blocks Discord message delivery. Keep Discord replies
  short and defer heavy work to scripts or background agents.

---

## 7. Context bleeds between channels

**Symptom.** Instance answers a question in #accounting by referencing a
conversation that happened in #sales.

**Root cause.** Claude Code Channels feeds all messages into one session
context. The older monolith architecture shared a single process across every
channel.

**Fix.** Run the hive (one process per channel) — already the default with
`start-hive.sh`. If you're seeing bleed inside the hive, the instance's
`access.json` is probably matching more than one channel. Check the `groups`
block — it should contain exactly one channel ID for that instance.

---

## 8. "Bun zombies" — tmux session alive, bot silent, `claude` pid missing

**Symptom.** `hive-status.sh` shows `NO_CLAUDE` or `NO_BUN`.

**Fix.** The watchdog restarts these automatically. Manual command:

    bash scripts/rotate-instance.sh <instance_name>

**Prevention.** Let the watchdog do preventive rotation every 18 hours
(`HIVE_MAX_AGE_HOURS`). Bun processes accumulate memory and flaky websocket
state after ~24h.

---

## 9. Bot responds in DMs you never approved

**Symptom.** A stranger DMs the bot and gets a reply.

**Fix.** Every instance ships with `access.json` set to `"dmPolicy": "deny"`
and an `allowFrom` list. If you copied older configs, verify:

    "dmPolicy": "deny",
    "allowFrom": ["<your discord user id>"]

---

## 10. `.mcp.json` keeps reappearing at the repo root

**Symptom.** Claude Code writes an `.mcp.json` every session even after you
delete it. It's noisy and leaks MCP config.

**Fix.** Ignore it in the repo — it's a per-workspace file Claude maintains.
The bundled `.gitignore` already covers it indirectly (via `tmp/`, `logs/`,
etc.), but you can add an explicit line if it bothers you.

---

## 11. Voice messages download but don't transcribe

**Symptom.** `.ogg` file appears in `.claude/channels/discord/inbox/` but no
transcript reaches the conversation.

**Checklist.**
1. `which whisper-cli && which ffmpeg` — both must be on the PATH for the
   PostToolUse hook.
2. Model present — `~/models/ggml-large-v3-turbo-q8_0.bin`.
3. Hook fired — `grep download_attachment ~/hive/session-logs/*.md` and check
   for matching calls in `/tmp/hive-watchdog.log` or stderr.
4. Hook timeout — transcribe-voice.sh default timeout is 120s. A very long
   voice memo on a cold GPU can exceed that; raise the timeout in
   `config/settings.json` if needed.

---

## 12. Renewing the Claude OAuth tokens

Tokens from `claude setup-token` last one year. To rotate:

    # 1. Delete the old token line from .hive-tokens
    vi .hive-tokens
    # 2. Re-run setup
    bash scripts/setup-tokens.sh
    # 3. Restart affected instances
    bash scripts/stop-hive.sh <bot_label>
    bash scripts/start-hive.sh <bot_label>

Put a calendar reminder 11 months out.
