#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
guard="$repo/scripts/bench-rollback-guard.sh"
[ -f "$guard" ] || { echo 'Missing bench rollback journal implementation' >&2; exit 1; }
d1=$(mktemp -d /tmp/nikas-rollback-bench-XXXXXX); rmdir "$d1"
d2=$(mktemp -d /tmp/nikas-rollback-bench-XXXXXX); rmdir "$d2"
d3=$(mktemp -d /tmp/nikas-rollback-bench-XXXXXX); rmdir "$d3"
d4=$(mktemp -d /tmp/nikas-rollback-bench-XXXXXX); rmdir "$d4"
trap 'rm -rf "$d1" "$d2" "$d3" "$d4"' EXIT HUP INT TERM
g() { sh "$guard" "$@"; }
reject() { if g "$@" >/dev/null 2>&1; then echo "Unexpected success: $1" >&2; exit 1; fi; }
# No mutation without an armed, ready worker; recovery is idempotent.
g prepare "$d1"
reject apply "$d1"
g arm "$d1"
reject apply "$d1"
g recover "$d1"
g recover "$d1"
grep -qx rolledback "$d1/state"
grep -qx BASELINE "$d1/current"
reject apply "$d1"
# A real worker races through the same file lock as the applying command.
g prepare "$d2"
g arm "$d2"
g timer "$d2" 10 & p=$!
i=0
while [ ! -f "$d2/ready" ]; do kill -0 "$p"; i=$((i+1)); [ "$i" -le 50 ]; sleep 0.1; done
g apply "$d2"
grep -qx CANDIDATE "$d2/current"
wait "$p"
grep -qx rolledback "$d2/state"
grep -qx BASELINE "$d2/current"
reject commit "$d2"
# An explicit commit is immune to a late timer and boot-style recovery.
g prepare "$d3"
g arm "$d3"
g timer "$d3" 10 & p=$!
i=0
while [ ! -f "$d3/ready" ]; do kill -0 "$p"; i=$((i+1)); [ "$i" -le 50 ]; sleep 0.1; done
g apply "$d3"
g commit "$d3"
g recover "$d3"
wait "$p"
grep -qx committed "$d3/state"
grep -qx CANDIDATE "$d3/current"
# Independent fresh invocation recovers a pending journal without a timer,
# including after a crash between writing the candidate and applied marker.
g prepare "$d4"
g arm "$d4"
printf 'CANDIDATE\n' > "$d4/current"
sh "$d4/guard.sh" recover "$d4"
grep -qx rolledback "$d4/state"
grep -qx BASELINE "$d4/current"
# Corrupt/missing baseline is not silently accepted.
printf 'INVALID\n' > "$d4/baseline"
reject recover "$d4"
echo ROLLBACK_JOURNAL_OK
