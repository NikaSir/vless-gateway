#!/bin/sh
# Use actual OpenWrt v24.10.2 UCI CLI against private fixtures only.
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
guard="$repo/scripts/bench-topology-guard.sh"
src=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
d=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$d"
host=$(mktemp -d /tmp/nikas-host-recovery-bench-XXXXXX); rmdir "$host"
live=$(mktemp -d /tmp/nikas-live-fixture-XXXXXX); rmdir "$live"
trap 'rm -rf "$src" "$d" "$host" "$live"' EXIT HUP INT TERM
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
echo LIVE_TOPOLOGY_REAL_UCI_OK
echo HOST_RECOVERY_REAL_UCI_OK
echo TOPOLOGY_REAL_UCI_OK
