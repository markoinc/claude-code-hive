# Progress

This file is the rolling status of the hive. Instances append to it at the
end of each session. Humans edit it freely.

## Current status
Fresh clone. Run `scripts/bootstrap.sh` to get online.

## Setup checklist
- [ ] Discord bot(s) created and invited to the server
- [ ] `.env.<bot_label>` written for each bot
- [ ] `config/instances.tsv` filled in with real channel IDs
- [ ] `scripts/bootstrap.sh` run successfully
- [ ] `scripts/setup-tokens.sh` run (`.hive-tokens` has one var per bot)
- [ ] Global `~/.claude/settings.json` rendered from the template
- [ ] Hive started: `bash scripts/start-hive.sh`
- [ ] At least one instance replies in Discord
- [ ] (Optional) launchd watchdog installed
- [ ] (Optional) mem0 memory backend running
- [ ] (Optional) Voice transcription working

## Active work
(Instances append here.)

## Blockers
(Anything stuck.)
