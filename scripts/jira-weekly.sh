#!/usr/bin/env bash
# Weekly Jira (AUD) summary -> posted into the "Jira Weekly" forum thread
# under #weekly-updates. Covers the last 7 days.
#
# Env: same as jira-digest.sh, plus DISCORD_WEBHOOK_URL / DISCORD_THREAD_ID
# pointed at the weekly webhook + "Jira Weekly" thread.
set -euo pipefail

: "${JIRA_BASE_URL:?JIRA_BASE_URL is not set}"
: "${JIRA_USER_EMAIL:?JIRA_USER_EMAIL is not set}"
: "${JIRA_API_TOKEN:?JIRA_API_TOKEN is not set}"
BASE="${JIRA_BASE_URL%/}"
PROJECT="${JIRA_PROJECT:-AUD}"
DRY_RUN="${DRY_RUN:-false}"

search() {
  curl -sS --fail-with-body --max-time 30 -u "${JIRA_USER_EMAIL}:${JIRA_API_TOKEN}" -G \
    --data-urlencode "jql=$1" \
    --data-urlencode "fields=summary,assignee,duedate" \
    --data-urlencode "maxResults=100" \
    "${BASE}/rest/api/3/search/jql" \
  | jq '[.issues[]? | {key, summary: .fields.summary, due: .fields.duedate,
      assignee: (.fields.assignee.displayName // "Unassigned")}]'
}

FINISHED='("Ready to TEST", "Done")'
DONE=$(search "project = ${PROJECT} AND status IN ${FINISHED} AND status CHANGED TO ${FINISHED} AFTER -7d ORDER BY assignee")
INPROG=$(search "project = ${PROJECT} AND status = \"In Progress\" ORDER BY assignee")
OVERDUE=$(search "project = ${PROJECT} AND duedate < startOfDay() AND statusCategory != Done ORDER BY duedate")

FROM=$(jq -nr '(now - 7 * 86400 + 19800) | strftime("%d %b")')
TO=$(TZ=IST-5:30 date '+%d %b')

MESSAGE=$(jq -n \
  --argjson done "$DONE" --argjson inprog "$INPROG" --argjson overdue "$OVERDUE" \
  --arg base "$BASE" --arg project "$PROJECT" --arg range "$FROM – $TO" '
  def clip($s; $n): if ($s | length) > $n then $s[0:($n-1)] + "…" else $s end;
  def fit($rows; $limit):
    (reduce $rows[] as $r ({out: [], len: 0, more: 0};
      if (.len + ($r | length) + 1) <= $limit
      then (.out += [$r] | .len += (($r | length) + 1))
      else .more += 1 end)) as $a
    | ($a.out | join("\n")) + (if $a.more > 0 then "\n… +" + ($a.more | tostring) + " more" else "" end);
  def ticket: "• [" + .key + "](" + $base + "/browse/" + .key + ") " + clip(.summary; 50) + " · " + .assignee;
  def section($title; $list):
    if ($list | length) == 0 then {name: ($title + " (0)"), inline: false, value: "- None"}
    else {name: ($title + " (" + ($list | length | tostring) + ")"), inline: false, value: fit($list | map(ticket); 1000)} end;
  {username: "Audit360 Jira Weekly",
   embeds: [{
     title: ("📊 Jira (AUD) Weekly Summary · " + $range),
     url: ($base + "/jira/software/projects/" + $project + "/boards"),
     description: ("**" + ($done | length | tostring) + "** ready to test/done this week · **"
       + ($inprog | length | tostring) + "** in progress · **" + ($overdue | length | tostring) + "** overdue"),
     color: 3447003,
     fields: [ section("✅ Ready to TEST / Done this week"; $done),
               section("🔄 In Progress"; $inprog),
               section("⏰ Overdue"; $overdue) ]}]}')

if [ "$DRY_RUN" = "true" ]; then
  echo "DRY_RUN=true, not posting. Message that would be sent:"
  echo "$MESSAGE" | jq .
  exit 0
fi

: "${DISCORD_WEBHOOK_URL:?DISCORD_WEBHOOK_URL is not set}"
: "${DISCORD_THREAD_ID:?DISCORD_THREAD_ID is not set}"
POST_URL="${DISCORD_WEBHOOK_URL}?thread_id=${DISCORD_THREAD_ID}"
printf '%s' "$MESSAGE" | curl -sS --fail-with-body --max-time 30 -H 'Content-Type: application/json' \
  -X POST -d @- "$POST_URL"
echo "Jira weekly summary posted: $(jq length <<<"$DONE") done this week"
