#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
script="$repo/scripts/bench-host-recovery.sh"
source_dir=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
base=$(mktemp -d /tmp/nikas-host-recovery-bench-XXXXXX); rmdir "$base"
trap 'rm -rf "$source_dir" "$base"*' EXIT HUP INT TERM
files='network firewall dhcp dropbear uhttpd'
for f in $files; do printf 'config %s\n option baseline original\n' "$f" >"$source_dir/$f"; chmod 640 "$source_dir/$f"; done
chmod 600 "$source_dir/dropbear"
prepare() { sh "$script" prepare "$1" "$source_dir"; }
g() { sh "$1/guard.sh" "$2" "$1" "${3:-}"; }
reject() { if "$@" >/dev/null 2>&1; then echo 'Unexpected success' >&2; exit 1; fi; }
verify() {
 for f in $files; do
  cmp "$1/system/etc/config/$f" "$1/$2/$f"
  [ "$(stat -c '%u:%g:%a' "$1/system/etc/config/$f")" = "$(stat -c '%u:%g:%a' "$source_dir/$f")" ]
 done
}
prepare "$base"
verify "$base" baseline
reject g "$base" apply
g "$base" arm
reject g "$base" apply
# Deliberately interrupt after one atomic replacement, before APPLIED.
cp -p "$base/candidate/network" "$base/system/etc/config/.network"; mv "$base/system/etc/config/.network" "$base/system/etc/config/network"
g "$base" recover-boot
verify "$base" baseline
g "$base" recover-boot
status=$(g "$base" status); printf "%s\n" "$status" | grep -qx STATE=rolledback
g "$base" source-unchanged "$source_dir" | grep -qx SOURCE_UNCHANGED
prepare "$base-commit"
g "$base-commit" arm
g "$base-commit" timer 10 & p=$!
i=0; until [ -f "$base-commit/ready" ]; do kill -0 "$p"; i=$((i+1)); [ "$i" -le 50 ]; sleep 0.1; done
g "$base-commit" apply
verify "$base-commit" candidate
g "$base-commit" commit
wait "$p"
g "$base-commit" recover-boot
verify "$base-commit" candidate
status=$(g "$base-commit" status); printf "%s\n" "$status" | grep -qx STATE=committed
prepare "$base-foreign"
g "$base-foreign" arm
chmod 644 "$base-foreign/system/etc/config/network"
reject g "$base-foreign" recover-boot
[ "$(stat -c %a "$base-foreign/system/etc/config/network")" = 644 ]
chmod 640 "$base-foreign/system/etc/config/network"
rm "$base-foreign/system/etc/config/network"; ln "$source_dir/network" "$base-foreign/system/etc/config/network"
reject g "$base-foreign" recover-boot
rm "$base-foreign/system/etc/config/network"; ln -s "$source_dir/network" "$base-foreign/system/etc/config/network"
reject g "$base-foreign" recover-boot
prepare "$base-corrupt"
g "$base-corrupt" arm
printf 'foreign data\n' >>"$base-corrupt/baseline/network"
reject g "$base-corrupt" recover-boot
prepare "$base-timer"
g "$base-timer" arm
g "$base-timer" timer 10 & p=$!
i=0; until [ -f "$base-timer/ready" ]; do kill -0 "$p"; i=$((i+1)); [ "$i" -le 50 ]; sleep 0.1; done
g "$base-timer" apply
wait "$p"
verify "$base-timer" baseline
status=$(g "$base-timer" status); printf "%s\n" "$status" | grep -qx STATE=rolledback
g "$base-timer" source-unchanged "$source_dir" | grep -qx SOURCE_UNCHANGED
# Explicitly prove source is not accepted as a journal or write target.
reject sh "$script" prepare /etc/config "$source_dir"
echo HOST_RECOVERY_JOURNAL_OK
