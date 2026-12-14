#!/usr/bin/env bash
# Run one PoE2 trade search and fetch the listings (official API, no login).
# Usage: bash tools/trade_fetch.sh "<league>" <query.json> <out_dir> [pages=2]
#   league: as the trade site names it, e.g. "Standard" (list: .../api/trade2/data/leagues)
#   pages:  10 listings per page, max 3 (rate limits)
# Writes <out_dir>/search.json and <out_dir>/fetch1.json ...; prints the trade site URL of the search.
# Rate limits (logged out): searches about 5 per 10 s, 15 per 60 s, 30 per 300 s. Breaking them
# locks the IP out for minutes, so this script does ONE search per run and never retries.
set -u
league="$1"; query="$2"; out="$3"; pages="${4:-2}"
[ "$pages" -gt 3 ] && pages=3
ua="poe2-agent-pob-headless/1.0"
host="https://www.pathofexile.com"
lg=$(printf '%s' "$league" | sed 's/ /%20/g')
mkdir -p "$out"

curl -s -m 30 -A "$ua" -H "Content-Type: application/json" -X POST -D "$out/search.headers" \
  --data @"$query" "$host/api/trade2/search/poe2/$lg" > "$out/search.json"

state=$(grep -i "^x-rate-limit-ip-state" "$out/search.headers" | tr -d '\r')
echo "search rate state: ${state#*: }   (limits: $(grep -i '^x-rate-limit-ip:' "$out/search.headers" | tr -d '\r' | cut -d' ' -f2))"
if grep -q '"error"' "$out/search.json"; then
  echo "SEARCH ERROR: $(cat "$out/search.json")"
  exit 2
fi

id=$(grep -o '"id":"[^"]*"' "$out/search.json" | head -1 | cut -d'"' -f4)
total=$(grep -o '"total":[0-9]*' "$out/search.json" | cut -d: -f2)
echo "total matches: ${total:-0}"
echo "trade site: $host/trade2/search/poe2/$lg/$id"
[ "${total:-0}" -eq 0 ] && exit 0

hashes=$(grep -o '"result":\[[^]]*\]' "$out/search.json" | grep -o '[0-9a-f]\{64\}')
for p in $(seq 1 "$pages"); do
  block=$(printf '%s\n' $hashes | sed -n "$(( (p-1)*10 + 1 )),$(( p*10 ))p" | paste -sd, -)
  [ -z "$block" ] && break
  curl -s -m 30 -A "$ua" -D "$out/fetch$p.headers" "$host/api/trade2/fetch/$block?query=$id" > "$out/fetch$p.json"
  fstate=$(grep -i "^x-rate-limit-ip-state" "$out/fetch$p.headers" | tr -d '\r')
  echo "fetch $p: $(grep -o "\"listing\":" "$out/fetch$p.json" | wc -l) listings   (rate state: ${fstate#*: })"
  if grep -q '"error"' "$out/fetch$p.json"; then
    echo "FETCH ERROR: $(head -c 300 "$out/fetch$p.json")"; rm -f "$out/fetch$p.json"; break
  fi
done
