#!/usr/bin/env bash
# Weekly Trello (Audit360 board) summary -> posted into the "Trello Weekly"
# forum thread under #weekly-updates. Shows current list counts, plus which
# cards moved into a Done-like list in the last 7 days (via the board's
# action log), mirroring synfra_automation's weekly-summary.sh Trello block.
#
# Env: same as trello-digest.sh, plus DISCORD_WEBHOOK_URL / DISCORD_THREAD_ID
# pointed at the weekly webhook + "Trello Weekly" thread.
set -euo pipefail

: "${TRELLO_KEY:?TRELLO_KEY is not set}"
: "${TRELLO_TOKEN:?TRELLO_TOKEN is not set}"
BOARD_ID="${TRELLO_BOARD_ID:-0nXBugRg}"
DRY_RUN="${DRY_RUN:-false}"
SINCE=$(jq -nr '(now - 7 * 86400) | todate')

trello() {
  curl -sS --fail-with-body --max-time 30 \
    -H "Authorization: OAuth oauth_consumer_key=\"${TRELLO_KEY}\", oauth_token=\"${TRELLO_TOKEN}\"" \
    "https://api.trello.com/1/$1"
}

LISTS=$(trello "boards/${BOARD_ID}/lists?fields=name")
CARDS=$(trello "boards/${BOARD_ID}/cards?fields=name,idList,shortUrl,due,dueComplete&filter=open")
ACTIONS=$(trello "boards/${BOARD_ID}/actions?filter=updateCard:idList,createCard&since=${SINCE}&limit=1000")
FROM=$(jq -nr '(now - 7 * 86400 + 19800) | strftime("%d %b")')
TO=$(TZ=IST-5:30 date '+%d %b')

MESSAGE=$(printf '%s\n%s\n%s' "$LISTS" "$CARDS" "$ACTIONS" | jq -s --arg range "$FROM – $TO" '
  . as [$lists, $cards, $actions]
  | def clip($s; $n): if ($s | length) > $n then $s[0:($n-1)] + "…" else $s end;
  def fit($rows; $limit):
    (reduce $rows[] as $r ({out: [], len: 0, more: 0};
      if (.len + ($r | length) + 1) <= $limit
      then (.out += [$r] | .len += (($r | length) + 1))
      else .more += 1 end)) as $a
    | ($a.out | join("\n")) + (if $a.more > 0 then "\n… +" + ($a.more | tostring) + " more" else "" end);
  def card: "• [" + clip(.name; 60) + "](" + .shortUrl + ")";

  ([$lists[] | select(.name | test("^(done|complete|completed)$"; "i")) | .id]) as $done_ids
  | ([$actions[] | select(((.data.listAfter.id // .data.list.id) as $l | $done_ids | index($l)) != null) | .data.card.id]) as $moved
  | ([$cards[] | select(.idList as $l | $done_ids | index($l)) | select(.id as $c | $moved | index($c))]) as $done_this_week

  | ([ $lists[] as $l | [$cards[] | select(.idList == $l.id)] as $in
       | {name: ($l.name + " (" + ($in | length | tostring) + ")"), inline: false,
          value: (if ($in | length) == 0 then "- None" else fit($in | map(card); 1000) end)} ]) as $state_fields

  | {username: "Audit360 Trello Weekly",
     embeds: [{
       title: ("📊 Trello (Audit360 board) Weekly Summary · " + $range),
       description: ("**" + ($done_this_week | length | tostring) + "** card" +
         (if ($done_this_week | length) == 1 then "" else "s" end) + " moved to a Done list this week"
         + (if ($done_ids | length) == 0 then " (no Done-like list found)" else "" end)),
       color: 3447003,
       fields: ([ if ($done_this_week | length) == 0 then empty
                  else {name: ("✅ Done this week (" + ($done_this_week | length | tostring) + ")"), inline: false,
                        value: fit($done_this_week | map(card); 1000)} end ]
                + $state_fields) }]}')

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
echo "Trello weekly summary posted."
