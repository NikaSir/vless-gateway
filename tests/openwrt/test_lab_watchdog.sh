#!/bin/sh
# Kill the lab orchestrator, not sing-box. A separate timer must still clean up.
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
log=$(mktemp)
trap 'rm -f "$log"' EXIT HUP INT TERM
NIKAS_LAB_DEADLINE=10 sh "$repo/scripts/bench-routes.sh" > "$log" 2>&1 &
parent=$!
i=0
while ! grep -q '^LAB_NAMESPACES=' "$log"; do
 kill -0 "$parent" || { cat "$log"; exit 1; }
 i=$((i + 1)); [ "$i" -le 100 ]; sleep 0.05
done
# In normal execution the lab is not yet finished (virtual HTTP server wait).
kill -KILL "$parent"
wait "$parent" 2>/dev/null || :
names=$(sed -n 's/^LAB_NAMESPACES=//p' "$log")
[ "$(printf '%s\n' "$names" | tr ',' '\n' | wc -l)" = 3 ]
sleep 13
printf '%s\n' "$names" | tr ',' '\n' | while IFS= read -r ns; do
 if ip netns list | awk '{print $1}' | grep -Fxq "$ns"; then
  echo "Watchdog left lab namespace: $ns" >&2; exit 1
 fi
done
echo INDEPENDENT_WATCHDOG_OK
