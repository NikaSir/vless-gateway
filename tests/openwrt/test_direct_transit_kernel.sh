#!/bin/sh
# CI-only real kernel fixture for the explicit DIRECT rule contract.
# It parses the actual generated UCI with pinned libuci and constructs a
# matching minimal nft model inside private namespaces, NOT actual fw4.
set -eu
umask 077
[ "$(id -u)" -eq 0 ] || { echo 'Root network namespace test required' >&2; exit 1; }
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
for cmd in ip nft uci curl python3; do command -v "$cmd" >/dev/null; done
work=$(mktemp -d)
src=$(mktemp -d /tmp/nikas-topology-source-XXXXXX)
journal=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$journal"
r=nikas-direct-r-$$; m=nikas-direct-m-$$; u=nikas-direct-u-$$; c=nikas-direct-c-$$
created=''
remove_namespaces() {
 for ns in $created; do
  ip netns pids "$ns" 2>/dev/null | while IFS= read -r pid; do kill -TERM "$pid" 2>/dev/null || :; done
 done
 for ns in $created; do ip netns del "$ns" 2>/dev/null || :; done
}
cleanup() {
 rc=$?; trap - EXIT HUP INT TERM
 if [ "$rc" -ne 0 ]; then
  for log in "$work/allowed.log" "$work/management.log"; do [ ! -f "$log" ] || tail -n 15 "$log"; done
 fi
 remove_namespaces; rm -rf "$work" "$src" "$journal"; exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
for f in network firewall dhcp; do printf 'config %s\n' "$f" >"$src/$f"; done
cat >"$src/dropbear" <<'UCI'
config dropbear
 option Port '22'
UCI
cat >"$src/uhttpd" <<'UCI'
config uhttpd 'main'
 list listen_http '0.0.0.0:80'
UCI
out=$(sh "$repo/scripts/bench-topology-guard.sh" prepare-direct-uci "$journal" "$src")
printf '%s\n' "$out" | grep -qx FIXTURE_UCI_PARSED
mkdir -m 700 "$work/parser" "$work/delta"
prefix=nikas_direct_fixture_$$
for f in network firewall dhcp; do cp "$journal/candidate/$f" "$work/parser/${prefix}_$f"; done
get() { uci -q -c "$work/parser" -t "$work/delta" get "${prefix}_$1"; }
mgmt_ip=$(get network.nikas_mgmt.ipaddr); up_ip=$(get network.nikas_up.ipaddr); down_ip=$(get network.nikas_down.ipaddr)
client_ip=$(get firewall.nikas_direct_http.src_ip); server_ip=$(get firewall.nikas_direct_http.dest_ip)
port=$(get firewall.nikas_direct_http.dest_port)
[ "$mgmt_ip" = 192.0.2.1 ] && [ "$up_ip" = 198.18.254.1 ] && [ "$down_ip" = 198.18.254.5 ]
[ "$client_ip" = 198.18.254.6 ] && [ "$server_ip" = 198.18.254.2 ] && [ "$port" = 8080 ]
for section in mgmt up down; do [ "$(get "network.nikas_$section.netmask")" = 255.255.255.252 ]; done
for rule in nikas_direct_http nikas_direct_icmp; do
 [ "$(get "firewall.$rule.family")" = ipv4 ]
 [ "$(get "firewall.$rule.src")" = down ]
 [ "$(get "firewall.$rule.dest")" = up ]
 [ "$(get "firewall.$rule.src_ip")" = "$client_ip" ]
 [ "$(get "firewall.$rule.dest_ip")" = "$server_ip" ]
 [ "$(get "firewall.$rule.target")" = ACCEPT ]
done
[ "$(get firewall.nikas_direct_http.proto)" = tcp ]
[ "$(get firewall.nikas_direct_icmp.proto)" = icmp ]
[ "$(get firewall.nikas_direct_icmp.icmp_type)" = echo-request ]
[ "$(get firewall.@defaults[0].forward)" = REJECT ]
ip -4 rule show >"$work/rules-before"
ip -4 route show table all >"$work/routes-before"
nft list tables >"$work/tables-before"
for ns in "$r" "$m" "$u" "$c"; do
 ip netns add "$ns"; created="$created $ns"; ip -n "$ns" link set lo up
done
pair() {
 ip -n "$r" link add "$1" type veth peer name "$2"
 ip -n "$r" link set "$2" netns "$3"
 ip -n "$r" link set "$1" up
 ip -n "$3" link set "$2" up
 ip -n "$r" addr add "$4/30" dev "$1"
 ip -n "$3" addr add "$5/30" dev "$2"
}
pair eth0 admin "$m" "$mgmt_ip" 192.0.2.2
pair eth1 upstream "$u" "$up_ip" "$server_ip"
pair eth2 downstream "$c" "$down_ip" "$client_ip"
ip -n "$c" route add "$server_ip/32" via "$down_ip"
ip -n "$u" route add "$client_ip/32" via "$up_ip"
# Explicit negative probes must reach router, not fail for absence of routes.
ip -n "$c" route add "$mgmt_ip/32" via "$down_ip"
ip -n "$u" route add "$mgmt_ip/32" via "$up_ip"
ip -n "$m" route add "$server_ip/32" via "$mgmt_ip"
ip netns exec "$r" sysctl -w net.ipv4.ip_forward=1 >/dev/null
# Enable IPv6 forwarding in the model so the explicit IPv6 deny is observable.
for ns in "$r" "$u" "$c"; do ip netns exec "$ns" sysctl -w net.ipv6.conf.all.disable_ipv6=0 >/dev/null; done
ip netns exec "$r" sysctl -w net.ipv6.conf.all.forwarding=1 >/dev/null
ip -n "$r" -6 addr add fd13:1::1/64 dev eth1 nodad
ip -n "$u" -6 addr add fd13:1::2/64 dev upstream nodad
ip -n "$r" -6 addr add fd13:2::1/64 dev eth2 nodad
ip -n "$c" -6 addr add fd13:2::2/64 dev downstream nodad
ip -n "$c" -6 route add fd13:1::2/128 via fd13:2::1
ip -n "$u" -6 route add fd13:2::2/128 via fd13:1::1
cat >"$work/model.nft" <<NFT
table inet nikas_direct_model {
 counter v6_denied {}
 chain input {
  type filter hook input priority filter; policy drop;
  iifname "lo" accept
  ct state established,related accept
  icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert } accept
  iifname "eth0" ip saddr 192.0.2.2 tcp dport { 22, 80, 443 } accept
  iifname "eth0" ip saddr 192.0.2.2 icmp type echo-request accept
 }
 chain forward {
  type filter hook forward priority filter; policy drop;
  ct state established,related accept
  iifname "eth2" oifname "eth1" ip saddr $client_ip ip daddr $server_ip tcp dport $port counter accept
  iifname "eth2" oifname "eth1" ip saddr $client_ip ip daddr $server_ip icmp type echo-request counter accept
  meta nfproto ipv6 counter name v6_denied drop
 }
}
NFT
ip netns exec "$r" nft -f "$work/model.nft"
mkdir "$work/www"; printf 'NIKAS_DIRECT_OK\n' >"$work/www/index.html"
server() { ip netns exec "$1" python3 -m http.server "$2" --bind "$3" --directory "$work/www" >"$work/$4.log" 2>&1 & }
ip netns exec "$u" python3 "$repo/scripts/direct-test-server.py" >"$work/allowed.log" 2>&1 &
server "$r" 80 "$mgmt_ip" management
sleep 1
request() { ip netns exec "$1" curl --noproxy '*' -fsS --connect-timeout 2 --max-time 3 "http://$2:$3/" | grep -qx NIKAS_DIRECT_OK; }
deny() {
 if ip netns exec "$1" curl --noproxy '*' -fsS --connect-timeout 1 --max-time 2 "http://$2:$3/" >/dev/null 2>&1; then
  echo 'Unexpected HTTP reachability' >&2; exit 1
 fi
}
request "$c" "$server_ip" "$port"
ip netns exec "$c" ping -c 1 -W 2 "$server_ip" >/dev/null
ip -n "$r" -4 route get "$server_ip" from "$client_ip" iif eth2 | grep -q 'dev eth1'
grep -Fx "SOURCE=$client_ip PORT=$port" "$work/allowed.log" >/dev/null
echo DIRECT_NO_NAT_OK
request "$u" "$server_ip" 8081
deny "$c" "$server_ip" 8081
if ip netns exec "$u" ping -c 1 -W 1 "$client_ip" >/dev/null 2>&1; then echo 'Reverse forwarding allowed' >&2; exit 1; fi
echo DIRECT_SCOPE_OK
request "$m" "$mgmt_ip" 80
deny "$c" "$mgmt_ip" 80
deny "$u" "$mgmt_ip" 80
deny "$m" "$server_ip" "$port"
echo DIRECT_MANAGEMENT_ISOLATED
if ip netns exec "$c" ping -6 -c 1 -W 2 fd13:1::2 >/dev/null 2>&1; then echo 'Unexpected IPv6 transit' >&2; exit 1; fi
ip netns exec "$r" nft list counter inet nikas_direct_model v6_denied | grep -Eq 'packets [1-9][0-9]*'
echo DIRECT_IPV6_MODEL_BLOCKED
for ns in "$r" "$m" "$u" "$c"; do
 [ -z "$(ip -n "$ns" -4 route show default)" ]
 [ -z "$(ip -n "$ns" -6 route show default)" ]
done
remove_namespaces; created=''
ip -4 rule show | cmp -s - "$work/rules-before"
ip -4 route show table all | cmp -s - "$work/routes-before"
nft list tables | cmp -s - "$work/tables-before"
echo DIRECT_KERNEL_MODEL_HOST_UNCHANGED
