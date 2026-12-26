#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
guard="$repo/scripts/bench-topology-guard.sh"
[ -f "$guard" ] || { echo 'Missing topology journal' >&2; exit 1; }
source_dir=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
d1=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$d1"
d2=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$d2"
d3=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$d3"
d4=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$d4"
trap 'rm -rf "$source_dir" "$d1" "$d2" "$d3" "$d4"' EXIT HUP INT TERM
for f in network firewall dhcp dropbear uhttpd; do printf 'config %s\n option baseline original\n' "$f" >"$source_dir/$f"; done
g() { sh "$guard" "$@"; }
reject() { if g "$@" >/dev/null 2>&1; then echo "Unexpected success: $1" >&2; exit 1; fi; }
ready() {
 n=0
 until [ -f "$1/ready" ]; do kill -0 "$p"; n=$((n+1)); [ "$n" -le 50 ]; sleep 0.1; done
}
g prepare "$d1" "$source_dir"
grep -q "option device 'eth0'" "$d1/candidate/network"
grep -q "option ipaddr '192.0.2.1'" "$d1/candidate/network"
grep -q "option device 'eth1'" "$d1/candidate/network"
grep -q "option device 'eth2'" "$d1/candidate/network"
if grep -Eq 'option gateway|option proto .dhcp.|config forwarding|option masq' "$d1/candidate/network" "$d1/candidate/firewall"; then exit 1; fi
reject apply "$d1"
g arm "$d1"
reject apply "$d1"
g timer "$d1" 10 & p=$!
ready "$d1"
g apply "$d1"
status=$(g status "$d1"); printf '%s\n' "$status" | grep -qx 'FILES=CANDIDATE'
wait "$p"
status=$(g status "$d1"); printf '%s\n' "$status" | grep -qx 'STATE=rolledback'
status=$(g status "$d1"); printf '%s\n' "$status" | grep -qx 'FILES=BASELINE'
for f in network firewall dhcp dropbear uhttpd; do cmp -s "$d1/current/$f" "$source_dir/$f"; done
g host-unchanged "$d1" "$source_dir" | grep -qx SOURCE_UNCHANGED
g prepare "$d2" "$source_dir"
g arm "$d2"; g timer "$d2" 10 & p=$!; ready "$d2"
g apply "$d2"; g commit "$d2"; wait "$p"
status=$(g status "$d2"); printf '%s\n' "$status" | grep -qx 'STATE=committed'
status=$(g status "$d2"); printf '%s\n' "$status" | grep -qx 'FILES=CANDIDATE'
g prepare "$d3" "$source_dir"; g arm "$d3"
# Simulate a crash after the first atomic replacement, before applied state.
cp "$d3/candidate/network" "$d3/current/network"
g recover "$d3"; g recover "$d3"
status=$(g status "$d3"); printf '%s\n' "$status" | grep -qx 'FILES=BASELINE'
g prepare "$d4" "$source_dir"; g arm "$d4"
printf 'foreign state\n' >"$d4/current/firewall"
reject recover "$d4"
grep -qx 'foreign state' "$d4/current/firewall"
printf 'foreign source\n' >"$source_dir/firewall"
reject host-unchanged "$d1" "$source_dir"
# Protect baseline against corruption and symlink redirection.
printf 'corrupt\n' >"$d3/baseline/network"
reject recover "$d3"
rm "$d4/current/network"
ln -s "$source_dir/network" "$d4/current/network"
reject recover "$d4"
echo TOPOLOGY_JOURNAL_OK
