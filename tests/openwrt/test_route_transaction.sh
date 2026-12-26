#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
guard="$repo/scripts/bench-route-guard.sh"
[ -f "$guard" ] || { echo 'Missing route transaction implementation' >&2; exit 1; }
d=$(mktemp -d)
trap 'rm -r "$d"' EXIT HUP INT TERM
# Even root must not alter the host namespace.
if sh "$guard" prepare "$d/journal" >"$d/refusal" 2>&1; then
 echo 'Host namespace accepted' >&2; exit 1
fi
grep -q 'Refusing non-lab namespace' "$d/refusal"
test ! -e "$d/journal"
sh "$repo/scripts/bench-routes.sh" --transaction >"$d/log" 2>&1 || { cat "$d/log"; exit 1; }
cat "$d/log"
for marker in BEFORE_DIRECT_OK TXN_FOREIGN_REFUSED TXN_UNARMED_REFUSED TXN_TIMER_ROLLBACK_OK TXN_COMMIT_OK TXN_PARTIAL_ROLLBACK_OK DURING_TUN_OK CHILD_FAILURE_DIRECT_OK AFTER_DIRECT_OK HOST_UNCHANGED; do
 grep -qx "$marker" "$d/log"
done
