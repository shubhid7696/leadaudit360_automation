#!/usr/bin/env bash
# Builds the daily Trello (Audit360 board) digest and posts it into the
# "Trello Updates" forum thread under #daily-updates.
#
# Env:
#   TRELLO_KEY, TRELLO_TOKEN   https://trello.com/power-ups/admin (key),
#                              a token generated against it (read access is enough)
#   TRELLO_BOARD_ID            default 0nXBugRg (Audit360 board short id)
#   DISCORD_WEBHOOK_URL        the #daily-updates channel webhook
#   DISCORD_THREAD_ID          the "Trello Updates" thread id
#   DRY_RUN=true                print instead of posting
set -euo pipefail

: "${TRELLO_KEY:?TRELLO_KEY is not set}"
: "${TRELLO_TOKEN:?TRELLO_TOKEN is not set}"
BOARD_ID="${TRELLO_BOARD_ID:-0nXBugRg}"
DRY_RUN="${DRY_RUN:-false}"

trello() {
  curl -sS --fail-with-body --max-time 30 \
    -H "Authorization: OAuth oauth_consumer_key=\"${TRELLO_KEY}\", oauth_token=\"${TRELLO_TOKEN}\"" \
    "https://api.trello.com/1/$1"
}

LISTS=$(trello "boards/${BOARD_ID}/lists?fields=name")
CARDS=$(trello "boards/${BOARD_ID}/cards?fields=name,idList,shortUrl,due,dueComplete&filter=open")
TODAY=$(TZ=IST-5:30 date '+%a %d %b')

MESSAGE=$(printf '%s\n%s' "$LISTS" "$CARDS" | jq -s --arg today "$TODAY" '
  . as [$lists, $cards]
  | def clip($s; $n): if ($s | length) > $n then $s[0:($n-1)] + "…" else $s end;
  def fit($rows; $limit):
    (reduce $rows[] as $r ({out: [], len: 0, more: 0};
      if (.len + ($r | length) + 1) <= $limit
      then (.out += [$r] | .len += (($r | length) + 1))
      else .more += 1 end)) as $a
    | ($a.out | join("\n")) + (if $a.more > 0 then "\n… +" + ($a.more | tostring) + " more" else "" end);
  def card: "• [" + clip(.name; 60) + "](" + .shortUrl + ")"
    + (if .due != null and (.dueComplete | not) then " · due " + (.due | split("T")[0]) else "" end);

  ([ $lists[] as $l | [$cards[] | select(.idList == $l.id)] as $in
     | {name: ($l.name + " (" + ($in | length | tostring) + ")"), inline: false,
        value: (if ($in | length) == 0 then "- None" else fit($in | map(card); 1000) end)} ]) as $fields
  | {username: "Audit360 Trello Digest",
     embeds: [{
       title: ("Trello (Audit360 board) — " + $today),
       description: ([$lists[] as $l | $l.name + ": " + ([$cards[] | select(.idList == $l.id)] | length | tostring)] | join(" · ")),
       color: 3447003,
       fields: $fields }]}')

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
echo "Trello digest posted."
