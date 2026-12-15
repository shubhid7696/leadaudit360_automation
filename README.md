# leadaudit360_automation

Automation scripts for the **Audit360** project (separate from Synfra —
own Jira site, own Trello board, own Discord server, own credentials).
Pulls daily/weekly status from Jira (AUD project) and Trello (Audit360
board), and posts summaries into the Audit360 Discord server's forum
threads.

The scripts are styled after `synfra_automation`'s bash/jq/curl digest
scripts (same jq idioms, same Discord embed shape), but run differently:
no self-hosted GitHub Actions runner here. Each script is pasted directly
into a **Dokploy Schedule**, the same way `synfra_automation/scripts/server-health.sh`
is run on Synfra's VPS — no GitHub Actions involved.

## Layout

```
scripts/
  jira-digest.sh     # daily Jira (AUD) digest -> "Jira Updates" thread
  trello-digest.sh   # daily Trello (Audit360 board) digest -> "Trello Updates" thread
  jira-weekly.sh      # last-7-days Jira summary -> "Jira Weekly" thread
  trello-weekly.sh    # weekly Trello summary -> "Trello Weekly" thread
  .env.example         # documents the env vars each schedule needs (reference only)
```

## Discord setup (already done)

Server: **Audit360** (shubhid7696 account)
- `#daily-updates` forum → persistent threads **Jira Updates**, **Trello Updates**
- `#weekly-updates` forum → persistent threads **Jira Weekly**, **Trello Weekly**
- Webhooks: `Audit360 Daily Updates Bot` (#daily-updates), `Audit360 Weekly Updates Bot`
  (#weekly-updates). Each script posts into a specific thread by appending
  `?thread_id=<id>` to the webhook URL (set as `DISCORD_THREAD_ID`).

## Credentials needed (not yet in any file in this repo)

- **Jira**: `JIRA_USER_EMAIL` + `JIRA_API_TOKEN` for the Atlassian account on
  `shubhid7696-1793425176116.atlassian.net`. Generate a token at
  https://id.atlassian.com/manage-profile/security/api-tokens
- **Trello**: `TRELLO_KEY` + `TRELLO_TOKEN` from https://trello.com/power-ups/admin
  (read access to the Audit360 board is enough)
- **Discord webhook URLs + thread IDs**: already captured, kept out of git
  (see below) — plug them into each Dokploy schedule directly.

## Running locally (optional, for testing with `DRY_RUN=true`)

```bash
cd scripts
export JIRA_BASE_URL=https://shubhid7696-1793425176116.atlassian.net
export JIRA_USER_EMAIL=... JIRA_API_TOKEN=...
export DISCORD_WEBHOOK_URL=... DISCORD_THREAD_ID=...
DRY_RUN=true ./jira-digest.sh   # prints the Discord payload instead of posting
```

Requires `bash`, `curl`, and `jq` (jq is almost certainly already on the
Dokploy VPS image; if not, `apt-get install -y jq`).

## Setting up the 4 Dokploy Schedules

On http://168.222.75.217:3000/dashboard/home → Schedules → Add Schedule
(timezone Asia/Kolkata), one per script:

| Task name | Cron (IST) | Script |
|---|---|---|
| Audit360 Jira daily | `30 7,19 * * 1-6` | contents of `scripts/jira-digest.sh` |
| Audit360 Trello daily | `35 7,19 * * 1-6` | contents of `scripts/trello-digest.sh` |
| Audit360 Jira weekly | `0 20 * * 6` | contents of `scripts/jira-weekly.sh` |
| Audit360 Trello weekly | `5 20 * * 6` | contents of `scripts/trello-weekly.sh` |

For each schedule's "Script" box: paste the `export VAR=...` lines for that
job's env vars (see `scripts/.env.example`) followed by the full contents of
the matching `.sh` file. Keep real tokens and webhook URLs only in Dokploy's
UI — never commit them to this repo.

Test a schedule without posting by prefixing with `export DRY_RUN=true`,
running it by hand once, then removing that line.

## Notes on the scripts

- `jira-digest.sh` posts once per person in an optional `JIRA_ACCOUNT_MAP`
  env var (`{"display name":"Jira account ID"}`, same format as Synfra's);
  left unset/empty, everyone's work goes into one "Audit360" message — fine
  for the current solo-dev setup, and easy to extend if the team grows.
- "In Progress" is matched by status **name**, not category, since AUD's
  workflow (Idea → Todo → In Progress → Ready to TEST → Done) may have
  other statuses sharing the "in progress" category in Jira's model.
- "Ready to TEST" and "Done" are counted together as finished, matching
  the original daily-update request.
