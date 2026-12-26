#!/bin/sh
# Use actual OpenWrt v24.10.2 UCI CLI against private fixtures only.
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
guard="$repo/scripts/bench-topology-guard.sh"
src=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
d=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$d"
host=$(mktemp -d /tmp/nikas-host-recovery-bench-XXXXXX); rmdir "$host"
live=$(mktemp -d /tmp/nikas-live-fixture-XXXXXX); rmdir "$live"
direct=$(mktemp -d /tmp/nikas-live-fixture-XXXXXX); rmdir "$direct"
trap 'rm -rf "$src" "$d" "$host" "$live" "$direct"' EXIT HUP INT TERM
for f in network firewall dhcp; do printf 'config %s\n option baseline original\n' "$f" >"$src/$f"; done
cat >"$src/dropbear" <<'UCI'
config dropbear
 option Interface 'lan'
 option Port '22'
 option PasswordAuth 'off'
 option RootPasswordAuth 'off'
UCI
cat >"$src/uhttpd" <<'UCI'
config uhttpd 'main'
 list listen_http '0.0.0.0:80'
 list listen_http '[::]:80'
 list listen_https '0.0.0.0:443'
 list listen_https '[::]:443'
 option redirect_https '1'
 option cert '/etc/uhttpd.crt'
 option key '/etc/uhttpd.key'
UCI
staged=${NIKAS_UCI_STAGED_TEST_DIR:-}
if [ -n "$staged" ]; then
 case "$staged" in /tmp/*/staged) ;; *) exit 1;; esac
 [ "$(command -v uci)" = "${staged%/staged}/fixture/uci" ] || exit 1
 [ -d "$staged" ] && [ ! -e "$staged/dropbear" ] || exit 1
 uci -q -c "$src" set 'dropbear.@dropbear[0].PasswordAuth=on'
 [ "$(uci -q -c "$src" get 'dropbear.@dropbear[0].PasswordAuth')" = on ]
 cp "$staged/dropbear" "$src/staged-before"
fi
out=$(sh "$guard" prepare-uci "$d" "$src")
printf '%s\n' "$out" | grep -qx FIXTURE_UCI_PARSED
# Read candidate bytes under private alias names too, so the planted
# default delta for the real package name cannot contaminate assertions.
mkdir -m 700 "$d/verify"
for f in network firewall dhcp dropbear uhttpd; do cp "$d/candidate/$f" "$d/verify/verified_$f"; done
read_uci() { uci -q -c "$d/verify" -t "$d/delta" get "verified_$1"; }
[ "$(read_uci 'dropbear.@dropbear[0].Interface')" = nikas_mgmt ]
[ "$(read_uci 'dropbear.@dropbear[0].PasswordAuth')" = off ]
[ "$(read_uci 'dropbear.@dropbear[0].RootPasswordAuth')" = off ]
[ "$(read_uci 'uhttpd.main.listen_http')" = '192.0.2.1:80' ]
[ "$(read_uci 'uhttpd.main.listen_https')" = '192.0.2.1:443' ]
[ "$(read_uci 'uhttpd.main.redirect_https')" = 1 ]
[ "$(read_uci 'uhttpd.main.cert')" = /etc/uhttpd.crt ]
[ "$(read_uci 'network.nikas_mgmt.device')" = eth0 ]
[ "$(read_uci 'network.nikas_up.auto')" = 0 ]
[ "$(read_uci 'network.nikas_down.auto')" = 0 ]
sh "$guard" host-unchanged "$d" "$src" | grep -qx SOURCE_UNCHANGED
if [ -n "$staged" ]; then
 sh "$guard" arm "$d"
 sh "$guard" timer "$d" 10 & p=$!
 n=0
 until [ -f "$d/ready" ]; do kill -0 "$p"; n=$((n+1)); [ "$n" -le 50 ]; sleep 0.1; done
 sh "$guard" apply "$d"
 wait "$p"
 status=$(sh "$guard" status "$d")
 printf '%s\n' "$status" | grep -qx STATE=rolledback
 sh "$guard" host-unchanged "$d" "$src" | grep -qx SOURCE_UNCHANGED
 cmp -s "$staged/dropbear" "$src/staged-before"
 [ "$(uci -q -c "$src" get 'dropbear.@dropbear[0].PasswordAuth')" = on ]
 echo UCI_STAGED_EDIT_UNCHANGED
fi
# The host-shaped recovery engine must use the same validated candidate.
chmod 640 "$src/network"; chmod 600 "$src/dropbear"
out=$(sh "$repo/scripts/bench-host-recovery.sh" prepare-uci "$host" "$src")
printf '%s\n' "$out" | grep -qx FIXTURE_UCI_PARSED
for f in network firewall dhcp dropbear uhttpd; do
 cmp "$host/candidate/$f" "$d/candidate/$f"
 [ "$(stat -c '%u:%g:%a' "$host/candidate/$f")" = "$(stat -c '%u:%g:%a' "$src/$f")" ]
done
sh "$host/guard.sh" source-unchanged "$host" "$src" | grep -qx SOURCE_UNCHANGED
if [ -n "$staged" ]; then cmp -s "$staged/dropbear" "$src/staged-before"; fi
out=$(sh "$repo/scripts/live-topology-guard.sh" prepare-fixture-uci "$live" "$src")
printf '%s\n' "$out" | grep -qx FIXTURE_UCI_PARSED
for f in network firewall dhcp dropbear uhttpd; do
 cmp "$live/candidate/$f" "$d/candidate/$f"
 [ "$(stat -c '%u:%g:%a' "$live/candidate/$f")" = "$(stat -c '%u:%g:%a' "$src/$f")" ]
done
if [ -n "$staged" ]; then cmp -s "$staged/dropbear" "$src/staged-before"; fi
out=$(sh "$repo/scripts/live-topology-guard.sh" prepare-fixture-direct-uci "$direct" "$src")
printf '%s\n' "$out" | grep -qx FIXTURE_UCI_PARSED
grep -qx direct "$direct/profile"
mkdir -m 700 "$direct/verify" "$direct/delta"
for f in network firewall dhcp dropbear uhttpd; do
 cp "$direct/candidate/$f" "$direct/verify/verified_direct_$f"
 [ "$(stat -c '%u:%g:%a' "$direct/candidate/$f")" = "$(stat -c '%u:%g:%a' "$src/$f")" ]
 cmp "$direct/baseline/$f" "$src/$f"
done
for f in dropbear uhttpd; do cmp "$direct/candidate/$f" "$d/candidate/$f"; done
read_direct() { uci -q -c "$direct/verify" -t "$direct/delta" get "verified_direct_$1"; }
[ "$(read_direct 'network.nikas_mgmt.ipaddr')" = 192.0.2.1 ]
[ "$(read_direct 'network.nikas_up.device')" = eth1 ]
[ "$(read_direct 'network.nikas_up.ipaddr')" = 198.18.254.1 ]
[ "$(read_direct 'network.nikas_down.device')" = eth2 ]
[ "$(read_direct 'network.nikas_down.ipaddr')" = 198.18.254.5 ]
for direction in up down; do
 [ "$(read_direct "network.nikas_$direction.proto")" = static ]
 [ "$(read_direct "network.nikas_$direction.netmask")" = 255.255.255.252 ]
 [ "$(read_direct "network.nikas_$direction.force_link")" = 1 ]
 if read_direct "network.nikas_$direction.gateway" >/dev/null 2>&1; then exit 1; fi
done
for direction in mgmt up down; do
 [ "$(read_direct "dhcp.nikas_$direction.ignore")" = 1 ]
 for feature in ra dhcpv6 ndp; do [ "$(read_direct "dhcp.nikas_$direction.$feature")" = disabled ]; done
done
[ "$(read_direct 'dhcp.@dnsmasq[0].port')" = 0 ]
[ "$(read_direct 'firewall.@defaults[0].forward')" = REJECT ]
for index in 0 1 2; do
 [ "$(read_direct "firewall.@zone[$index].input")" = REJECT ]
 [ "$(read_direct "firewall.@zone[$index].forward")" = REJECT ]
 if read_direct "firewall.@zone[$index].masq" >/dev/null 2>&1; then exit 1; fi
done
for rule in nikas_direct_http nikas_direct_icmp; do
 [ "$(read_direct "firewall.$rule.family")" = ipv4 ]
 [ "$(read_direct "firewall.$rule.src")" = down ]
 [ "$(read_direct "firewall.$rule.dest")" = up ]
 [ "$(read_direct "firewall.$rule.src_ip")" = 198.18.254.6 ]
 [ "$(read_direct "firewall.$rule.dest_ip")" = 198.18.254.2 ]
 [ "$(read_direct "firewall.$rule.target")" = ACCEPT ]
done
[ "$(read_direct 'firewall.nikas_direct_http.proto')" = tcp ]
[ "$(read_direct 'firewall.nikas_direct_http.dest_port')" = 8080 ]
[ "$(read_direct 'firewall.nikas_direct_icmp.proto')" = icmp ]
[ "$(read_direct 'firewall.nikas_direct_icmp.icmp_type')" = echo-request ]
if uci -q -c "$direct/verify" -t "$direct/delta" show verified_direct_firewall | grep -q '=forwarding$'; then exit 1; fi
if [ -n "$staged" ]; then cmp -s "$staged/dropbear" "$src/staged-before"; fi
echo DIRECT_TRANSIT_REAL_UCI_OK
echo LIVE_TOPOLOGY_REAL_UCI_OK
echo HOST_RECOVERY_REAL_UCI_OK
echo TOPOLOGY_REAL_UCI_OK
