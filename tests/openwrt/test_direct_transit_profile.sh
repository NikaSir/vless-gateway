#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
source_dir=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
journal=$(mktemp -d /tmp/nikas-live-fixture-XXXXXX); rmdir "$journal"
trap 'rm -rf "$source_dir" "$journal"' EXIT HUP INT TERM
files='network firewall dhcp dropbear uhttpd'
for f in $files; do printf 'config %s\n option baseline original\n' "$f" >"$source_dir/$f"; chmod 640 "$source_dir/$f"; done
chmod 600 "$source_dir/dropbear"
helper="$repo/scripts/live-topology-guard.sh"
sh "$helper" prepare-fixture-direct "$journal" "$source_dir"
grep -qx direct "$journal/profile"
grep -q "option ipaddr '198.18.254.1'" "$journal/candidate/network"
grep -q "option ipaddr '198.18.254.5'" "$journal/candidate/network"
grep -q "option dest_port '8080'" "$journal/candidate/firewall"
grep -q "option src_ip '198.18.254.6'" "$journal/candidate/firewall"
grep -q "option dest_ip '198.18.254.2'" "$journal/candidate/firewall"
if grep -Eq 'option gateway|option masq|config forwarding' "$journal/candidate/network" "$journal/candidate/firewall"; then exit 1; fi
g() { sh "$journal/guard.sh" "$1" "$journal" "${2:-}"; }
g arm
g timer 10 & p=$!
i=0; until [ -f "$journal/ready" ]; do kill -0 "$p"; i=$((i+1)); [ "$i" -le 50 ]; sleep 0.1; done
g apply
if g commit 2>/dev/null; then echo 'DIRECT commit allowed' >&2; exit 1; fi
wait "$p"
status=$(g status); printf '%s\n' "$status" | grep -qx STATE=reboot-pending
g recover-boot
status=$(g status); printf '%s\n' "$status" | grep -qx STATE=rolledback
for f in $files; do
 cmp "$source_dir/$f" "$journal/system/etc/config/$f"
 [ "$(stat -c '%u:%g:%a' "$source_dir/$f")" = "$(stat -c '%u:%g:%a' "$journal/system/etc/config/$f")" ]
done
# Corrupted profile cannot turn direct-only trial into committable management.
printf 'mgmt\n' >"$journal/profile"
if g status >/dev/null 2>&1; then echo 'Profile tampering accepted' >&2; exit 1; fi
if sh "$helper" activate-direct "$journal" ISOLATED_DIRECT_TRIAL >/dev/null 2>&1; then exit 1; fi
echo DIRECT_TRANSIT_PROFILE_OK
