#!/bin/sh
# Use actual OpenWrt v24.10.2 UCI CLI against private fixtures only.
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
guard="$repo/scripts/bench-topology-guard.sh"
src=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
d=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$d"
trap 'rm -rf "$src" "$d"' EXIT HUP INT TERM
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
out=$(sh "$guard" prepare-uci "$d" "$src")
printf '%s\n' "$out" | grep -qx FIXTURE_UCI_PARSED
read_uci() { uci -q -c "$d/candidate" -t "$d/delta" get "$1"; }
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
echo TOPOLOGY_REAL_UCI_OK
