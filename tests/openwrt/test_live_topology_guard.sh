#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
source_dir=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
base=$(mktemp -d /tmp/nikas-live-fixture-XXXXXX); rmdir "$base"
trap 'rm -rf "$source_dir" "$base"*' EXIT HUP INT TERM
files='network firewall dhcp dropbear uhttpd'
for f in $files; do printf 'config %s\n option baseline original\n' "$f" >"$source_dir/$f"; chmod 640 "$source_dir/$f"; done
chmod 600 "$source_dir/dropbear"
helper="$repo/scripts/live-topology-guard.sh"
prepare() { sh "$helper" prepare-fixture "$1" "$source_dir"; }
g() { sh "$1/guard.sh" "$2" "$1" "${3:-}"; }
reject() { if "$@" >/dev/null 2>&1; then echo 'Unexpected success' >&2; exit 1; fi; }
state() { status=$(g "$1" status); printf '%s\n' "$status" | grep -qx "STATE=$2"; }
verify() {
 for f in $files; do
  cmp "$1/system/etc/config/$f" "$1/$2/$f"
  [ "$(stat -c '%u:%g:%a' "$1/system/etc/config/$f")" = "$(stat -c '%u:%g:%a' "$source_dir/$f")" ]
 done
}
ready() {
 n=0; until [ -f "$1/ready" ]; do kill -0 "$p"; n=$((n+1)); [ "$n" -le 50 ]; sleep 0.1; done
}
prepare "$base"
reject g "$base" apply
g "$base" arm
reject g "$base" apply
# Simulated interruption while file publication is pending.
cp -p "$base/candidate/network" "$base/system/etc/config/.network"; mv "$base/system/etc/config/.network" "$base/system/etc/config/network"
g "$base" recover-boot
state "$base" rolledback
verify "$base" baseline
g "$base" recover-boot
prepare "$base-timer"
g "$base-timer" arm
g "$base-timer" timer 10 & p=$!
ready "$base-timer"
g "$base-timer" apply
verify "$base-timer" candidate
wait "$p"
state "$base-timer" reboot-pending
verify "$base-timer" baseline
g "$base-timer" recover-boot
state "$base-timer" rolledback
prepare "$base-commit"
g "$base-commit" arm
g "$base-commit" timer 10 & p=$!
ready "$base-commit"
g "$base-commit" apply
g "$base-commit" commit
wait "$p"
g "$base-commit" recover-boot
state "$base-commit" committed
verify "$base-commit" candidate
g "$base-commit" rollback
state "$base-commit" reboot-pending
g "$base-commit" recover-boot
verify "$base-commit" baseline
prepare "$base-foreign"
g "$base-foreign" arm
chmod 644 "$base-foreign/system/etc/config/network"
reject g "$base-foreign" recover-boot
[ "$(stat -c %a "$base-foreign/system/etc/config/network")" = 644 ]
chmod 640 "$base-foreign/system/etc/config/network"
rm "$base-foreign/system/etc/config/network"; ln -s "$source_dir/network" "$base-foreign/system/etc/config/network"
reject g "$base-foreign" recover-boot
prepare "$base-corrupt"
g "$base-corrupt" arm
printf 'foreign data\n' >>"$base-corrupt/baseline/network"
reject g "$base-corrupt" recover-boot
reject sh "$helper" prepare-fixture /etc/config "$source_dir"
reject sh "$helper" activate "$base-commit" ISOLATED_CONSOLE_TRIAL
prepare "$base-expiry"
g "$base-expiry" arm
printf '0\n' >"$base-expiry/ready"
reject g "$base-expiry" apply
verify "$base-expiry" baseline
g "$base-expiry" recover-boot
state "$base-expiry" rolledback
prepare "$base-late"
g "$base-late" arm
g "$base-late" timer 10 & p=$!
ready "$base-late"
g "$base-late" apply
printf '0\n' >"$base-late/ready"
reject g "$base-late" commit
wait "$p"
state "$base-late" reboot-pending
g "$base-late" recover-boot
verify "$base-late" baseline
prepare "$base-resume"
g "$base-resume" arm
sh "$base-resume/guard.sh" timer "$base-resume" 10 & p=$!
ready "$base-resume"
g "$base-resume" apply
original_deadline=$(cat "$base-resume/ready")
kill -KILL "$p"; wait "$p" 2>/dev/null || true
# procd restarts the same entry point after a killed worker; deadline is not extended.
g "$base-resume" timer 10
[ "$(cat "$base-resume/ready")" = "$original_deadline" ]
state "$base-resume" reboot-pending
g "$base-resume" recover-boot
verify "$base-resume" baseline
# Source must remain independent and untouched.
for f in $files; do cmp "$source_dir/$f" "$base/baseline/$f"; done
echo LIVE_TOPOLOGY_TRANSACTION_OK
