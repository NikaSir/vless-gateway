#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
source_dir=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
d=$(mktemp -d /tmp/nikas-host-recovery-bench-XXXXXX); rmdir "$d"
trap 'rm -rf "$source_dir" "$d"' EXIT HUP INT TERM
for f in network firewall dhcp dropbear uhttpd; do printf 'config %s\n option baseline original\n' "$f" >"$source_dir/$f"; done
sh "$repo/scripts/bench-host-recovery.sh" prepare "$d" "$source_dir"
sh "$d/guard.sh" arm "$d"
cp -p "$d/candidate/network" "$d/system/etc/config/.network"; mv "$d/system/etc/config/.network" "$d/system/etc/config/network"
# Shellcheck source=../../scripts/bench-host-recovery-init
# shellcheck disable=SC1091
. "$repo/scripts/bench-host-recovery-init"
# Unselected journal is ignored. The same function is used by the real START=05 hook.
recover_selected "$d"
test ! -e "$d/boot-seen"
cmp "$d/candidate/network" "$d/system/etc/config/network"
printf 'BOOT_REHEARSAL\n' >"$d/boot-enabled"; chmod 600 "$d/boot-enabled"
recover_selected "$d"
cmp "$d/boot-seen" /proc/sys/kernel/random/boot_id
for f in network firewall dhcp dropbear uhttpd; do cmp "$d/system/etc/config/$f" "$source_dir/$f"; done
status=$(sh "$d/guard.sh" status "$d")
printf '%s\n' "$status" | grep -qx STATE=rolledback
[ "$START" = 05 ]
# A corrupted persistent executable must not run or produce a fresh marker.
rm "$d/boot-seen"
printf '\nprintf UNSAFE >"%s/unsafe"\n' "$d" >>"$d/guard.sh"
if recover_selected "$d"; then echo 'Corrupt guard accepted' >&2; exit 1; fi
test ! -e "$d/unsafe"
test ! -e "$d/boot-seen"
echo HOST_RECOVERY_BOOT_ENTRY_OK
