#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
source_dir=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
journal=$(mktemp -d /tmp/nikas-live-fixture-XXXXXX); rmdir "$journal"
trap 'rm -rf "$source_dir" "$journal"' EXIT HUP INT TERM
for f in network firewall dhcp dropbear uhttpd; do printf 'config %s\n option baseline original\n' "$f" >"$source_dir/$f"; done
sh "$repo/scripts/live-topology-guard.sh" prepare-fixture "$journal" "$source_dir"
sh "$journal/guard.sh" arm "$journal"
cp -p "$journal/candidate/network" "$journal/system/etc/config/.network"; mv "$journal/system/etc/config/.network" "$journal/system/etc/config/network"
# shellcheck disable=SC1091
. "$repo/scripts/live-topology-init"
recover_checked "$journal" fixture
status=$(sh "$journal/guard.sh" status "$journal"); printf '%s\n' "$status" | grep -qx STATE=rolledback
for f in network firewall dhcp dropbear uhttpd; do cmp "$journal/system/etc/config/$f" "$source_dir/$f"; done
[ "$START" = 05 ]
printf '\nprintf UNSAFE >"%s/unsafe"\n' "$journal" >>"$journal/guard.sh"
if recover_checked "$journal" fixture; then exit 1; fi
test ! -e "$journal/unsafe"
echo LIVE_TOPOLOGY_BOOT_ENTRY_OK
