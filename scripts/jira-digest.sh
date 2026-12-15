#!/usr/bin/env bash
# Builds the daily Jira (AUD) digest and posts it into the "Jira Updates"
# forum thread under #daily-updates on the Audit360 Discord server.
#
# Modeled on synfra_automation/scripts/jira-digest.sh, trimmed for a
# single-project, small-team setup (no per-person account map by default --
# add one via JIRA_ACCOUNT_MAP if the team grows, same format as Synfra's).
#
# Env:
#   JIRA_BASE_URL      e.g. https://shubhid7696-1793425176116.atlassian.net
#   JIRA_USER_EMAIL    Atlassian account email that owns the API token
#   JIRA_API_TOKEN     https://id.atlassian.com/manage-profile/security/api-tokens
#   JIRA_PROJECT       default AUD
#   DISCORD_WEBHOOK_URL   the #daily-updates channel webhook
#   DISCORD_THREAD_ID     the "Jira Updates" thread id
#   JIRA_ACCOUNT_MAP   optional, {"github-or-display-name":"Jira account ID"} -- one message per person
#   DIGEST_LABEL       optional, force "Start of day" / "End of day" (else decided from IST clock)
#   DRY_RUN=true       print instead of posting
set -euo pipefail

: "${JIRA_BASE_URL:?JIRA_BASE_URL is not set}"
: "${JIRA_USER_EMAIL:?JIRA_USER_EMAIL is not set}"
: "${JIRA_API_TOKEN:?JIRA_API_TOKEN is not set}"
BASE="${JIRA_BASE_URL%/}"
PROJECT="${JIRA_PROJECT:-AUD}"
DRY_RUN="${DRY_RUN:-false}"
JIRA_ACCOUNT_MAP="${JIRA_ACCOUNT_MAP:-"{}"}"

# $1 = JQL -> JSON array of {key, summary, status, account, assignee, due}
search() {
  curl -sS --fail-with-body --max-time 30 -u "${JIRA_USER_EMAIL}:${JIRA_API_TOKEN}" -G \
    --data-urlencode "jql=$1" \
    --data-urlencode "fields=summary,status,assignee,duedate" \
    --data-urlencode "maxResults=100" \
    "${BASE}/rest/api/3/search/jql" \
  | jq '[.issues[]? | {key, summary: .fields.summary, status: .fields.status.name,
      account: (.fields.assignee.accountId // ""),
      assignee: (.fields.assignee.displayName // "Unassigned"),
      due: .fields.duedate}]'
}

# "Ready to TEST" and "Done" count together as finished.
FINISHED='("Ready to TEST", "Done")'
IN_PROGRESS=$(search "project = ${PROJECT} AND status = \"In Progress\" ORDER BY assignee, duedate")
OVERDUE=$(search "project = ${PROJECT} AND duedate < startOfDay() AND statusCategory != Done ORDER BY duedate")
BLOCKED=$(search "project = ${PROJECT} AND statusCategory != Done AND (status = Blocked OR flagged = Impediment) ORDER BY assignee")

TODAY=$(TZ=IST-5:30 date '+%a %d %b')
if [ -n "${DIGEST_LABEL:-}" ]; then
  LABEL="$DIGEST_LABEL"
elif [ "$(TZ=IST-5:30 date +%H)" -lt 14 ]; then
  LABEL="Start of day"
else
  LABEL="End of day"
fi

DONE_TODAY='[]'
if [ "$LABEL" = "End of day" ]; then
  DONE_TODAY=$(search "project = ${PROJECT} AND status CHANGED TO ${FINISHED} AFTER startOfDay() AND status IN ${FINISHED} ORDER BY assignee")
fi

MESSAGES=$(jq -n \
  --argjson inprog "$IN_PROGRESS" --argjson overdue "$OVERDUE" --argjson blocked "$BLOCKED" --argjson done "$DONE_TODAY" \
  --argjson accounts "$JIRA_ACCOUNT_MAP" \
  --arg base "$BASE" --arg project "$PROJECT" --arg today "$TODAY" --arg label "$LABEL" '
  def clip($s; $n): if ($s | length) > $n then $s[0:($n-1)] + "â¦" else $s end;
  def count: length | tostring;
  def link: "[" + .key + "](" + $base + "/browse/" + .key + ")";
  def late: if .due == null then ""
    else ((((now | floor) - ((.due + "T00:00:00Z") | fromdateiso8601)) / 86400) | floor) as $d
    | " Â· due " + .due + (if $d > 0 then " (" + ($d | tostring) + "d late)" else "" end)
    end;
  def fit($rows; $limit):
    (reduce $rows[] as $r ({out: [], len: 0, more: 0};
      if (.len + ($r | length) + 1) <= $limit
      then (.out += [$r] | .len += (($r | length) + 1))
      else .more += 1 end)) as $a
    | ($a.out | join("\n")) + (if $a.more > 0 then "\nâ¦ +" + ($a.more | tostring) + " more" else "" end);

  def person($name; $d; $p; $o; $b; $named):
    def section($title; $list; $due):
      if ($list | length) == 0 then empty
      else {name: ($title + " (" + ($list | count) + ")"), inline: false,
        value: fit($list | map("â¢ " + link + " " + clip(.summary; 58)
          + (if $named then " Â· " + .assignee else "" end)
          + (if $due then late else "" end)); 1000)} end;
    {username: "Audit360 Jira Digest",
      embeds: [{
        title: ($name + " â " + $label + " Â· " + $today),
        url: ($base + "/jira/software/projects/" + $project + "/boards"),
        description: ("**" + ($p | count) + "** in progress Â· **" + ($o | count) + "** overdue Â· **"
          + ($b | count) + "** blocked"
          + (if $label == "End of day" then " Â· **" + ($d | count) + "** ready to test/done today" else "" end)),
        color: (if (($o | length) + ($b | length)) > 0 then 15158332 else 3066993 end),
        fields: [ section("â Ready to TEST / Done today"; $d; false),
                  section("ð In Progress"; $p; true),
                  section("â° Overdue"; $o; true),
                  section("ð§ Blocked"; $b; true) ]}]};

  ($accounts | to_entries) as $members
  | [ $members[] | .key as $login | .value as $id
      | def mine: map(select(.account == $id));
      (($inprog + $overdue + $blocked + $done | mine | .[0].assignee) // $login) as $name
      | person("ð¤ " + $name; ($done | mine); ($inprog | mine); ($overdue | mine); ($blocked | mine); false) ]
  | def others: map(select(.account as $a | [$members[].value] | index($a) | not));
  . + (if ($inprog + $overdue + $blocked + $done | others | length) == 0 and ($members | length) > 0 then []
       else [person("Audit360"; ($done | others); ($inprog | others);
                     ($overdue | others); ($blocked | others); true)] end)')

if [ "$DRY_RUN" = "true" ]; then
  echo "DRY_RUN=true, not posting. Messages that would be sent:"
  echo "$MESSAGES" | jq .
  exit 0
fi

: "${DISCORD_WEBHOOK_URL:?DISCORD_WEBHOOK_URL is not set}"
: "${DISCORD_THREAD_ID:?DISCORD_THREAD_ID is not set}"
POST_URL="${DISCORD_WEBHOOK_URL}?thread_id=${DISCORD_THREAD_ID}"
while IFS= read -r message; do
  printf '%s' "$message" | curl -sS --fail-with-body --max-time 30 -H 'Content-Type: application/json' \
    -X POST -d @- "$POST_URL"
  sleep 1
done < <(jq -c '.[]' <<<"$MESSAGES")
echo "Jira digest posted: $(jq length <<<"$MESSAGES") messages, $(jq length <<<"$IN_PROGRESS") in progress, $(jq length <<<"$OVERDUE") overdue, $(jq length <<<"$BLOCKED") blocked"
