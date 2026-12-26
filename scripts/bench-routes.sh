#!/bin/sh
# Bench-only: three private network namespaces; no physical port, external
# network, fw4 reload or provider credential is used. Linux/OpenWrt iproute2.
set -eu
umask 077
case ${1:-} in "") transaction=0;; --transaction) transaction=1;; *) echo "Invalid bench mode" >&2; exit 1;; esac
script_dir=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
# shellcheck source=scripts/lib/bench-http.sh
. "$script_dir/lib/bench-http.sh"
[ "$(id -u)" = 0 ] || { echo 'Root required' >&2; exit 1; }
box=${SING_BOX_BIN:-sing-box}
case ${NIKAS_LAB_DEADLINE:-60} in 10|20|30|60) ;; *) echo 'Invalid lab deadline' >&2; exit 1;; esac
deadline=${NIKAS_LAB_DEADLINE:-60}
for tool in ip nft curl; do command -v "$tool" >/dev/null; done
command -v "$box" >/dev/null
# This exact file survived an interrupted auto_redirect on FriendlyWrt.
[ ! -e /etc/nftables.d/0-sing-box-auto-redirect.nft ] || { echo 'Stale auto_redirect include: stop and inspect' >&2; exit 1; }
work=$(mktemp -d)
r=nikas-lab-r-$$; c=nikas-lab-c-$$; u=nikas-lab-u-$$
created=''; watcher=''; sb=''; http=''
# Only private namespaces created by this invocation are ever targeted.
remove_namespaces() {
 for ns in $created; do
  ip netns pids "$ns" 2>/dev/null | while IFS= read -r pid; do kill -TERM "$pid" 2>/dev/null || :; done
 done
 sleep 1
 for ns in $created; do
  ip netns pids "$ns" 2>/dev/null | while IFS= read -r pid; do kill -KILL "$pid" 2>/dev/null || :; done
  ip netns del "$ns" 2>/dev/null || :
 done
}
cleanup() {
 status=$?
 trap - EXIT HUP INT TERM
 if [ -n "$watcher" ]; then kill "$watcher" 2>/dev/null || :; wait "$watcher" 2>/dev/null || :; fi
 if [ "$status" -ne 0 ] && [ -f "$work/box.log" ]; then tail -n 25 "$work/box.log"; fi
 remove_namespaces
 rm -r "$work"
 exit "$status"
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
ip -4 rule show > "$work/rules-before"
ip -4 route show table all > "$work/routes-before"
nft list tables > "$work/tables-before"
for ns in "$r" "$c" "$u"; do
 ip netns add "$ns"
 created="$created $ns"
 ip -n "$ns" link set lo up
done
# Independent timed rollback. It is not tied to the launching SSH session.
# It targets the unique namespaces only, even if the parent is SIGKILLed.
(
 trap '' HUP
 sleep "$deadline" & timer=$!
 trap 'kill "$timer" 2>/dev/null || :; exit 0' TERM INT
 wait "$timer"
 remove_namespaces
 rm -r "$work" 2>/dev/null || :
) </dev/null >/dev/null 2>&1 &
watcher=$!
echo "LAB_NAMESPACES=$r,$c,$u"
pair() {
 ip -n "$r" link add "$1" type veth peer name "$2"
 ip -n "$r" link set "$2" netns "$3"
 ip -n "$r" link set "$1" up
 ip -n "$3" link set "$2" up
 ip -n "$r" addr add "$4" dev "$1"
 ip -n "$3" addr add "$5" dev "$2"
}
pair labdata clientdata "$c" 198.18.254.1/30 198.18.254.2/30
pair labmgmt clientmgmt "$c" 198.18.254.5/30 198.18.254.6/30
pair labup uplink "$u" 198.18.254.9/30 198.18.254.10/30
ip -n "$c" route add default via 198.18.254.1
ip -n "$r" route add default via 198.18.254.10
# Simulated upstream returns the client's un-NATed DIRECT traffic.
ip -n "$u" route add 198.18.254.0/30 via 198.18.254.9
ip netns exec "$r" sysctl -w net.ipv4.ip_forward=1 >/dev/null
prepare_lab_http_fixture "$work"
if command -v uhttpd >/dev/null; then
 ip netns exec "$u" uhttpd -f -h "$work/www" -p 198.18.254.10:8080 > "$work/http.log" 2>&1 & http=$!
else
 ip netns exec "$u" python3 -m http.server 8080 --bind 198.18.254.10 --directory "$work/www" > "$work/http.log" 2>&1 & http=$!
fi
sleep 1; kill -0 "$http"
request() { ip netns exec "$c" curl --noproxy '*' -fsS --max-time 4 http://198.18.254.10:8080/ | grep -qx NIKAS_LAB_OK; }
management() { ip netns exec "$c" ping -c 2 -W 2 198.18.254.5 >/dev/null; }
lookup() { ip -n "$r" -4 route get 198.18.254.10 from 198.18.254.2 iif labdata; }
request; management; echo BEFORE_DIRECT_OK
cat > "$work/box.json" <<'JSON'
{"log":{"level":"debug"},"inbounds":[{"type":"tun","tag":"tun-in","interface_name":"lab-tun","address":["172.31.255.1/30"],"stack":"system","auto_route":false,"auto_redirect":false}],"outbounds":[{"type":"direct","tag":"direct"}],"route":{"final":"direct"}}
JSON
ip netns exec "$r" "$box" check -c "$work/box.json"
ip netns exec "$r" "$box" run -c "$work/box.json" > "$work/box.log" 2>&1 & sb=$!
i=0
while ! ip -n "$r" link show lab-tun >/dev/null 2>&1; do
 kill -0 "$sb"; i=$((i + 1)); [ "$i" -le 10 ]; sleep 1
done
if [ "$transaction" -eq 1 ]; then
 guard() { ip netns exec "$r" sh "$script_dir/bench-route-guard.sh" "$@"; }
 txn_reject() { if guard "$@" >/dev/null 2>&1; then echo "Unexpected transaction success: $1" >&2; exit 1; fi; }
 start_txn() {
  journal=$1
  guard prepare "$journal"
  txn_reject apply "$journal"
  guard arm "$journal"
  ip netns exec "$r" sh "$script_dir/bench-route-guard.sh" timer "$journal" 10 & worker=$!
  j=0
  until [ -f "$journal/ready" ]; do
   kill -0 "$worker"; j=$((j+1)); [ "$j" -le 8 ]; sleep 1
  done
 }
 # Refuse a pre-existing, foreign route and leave it intact.
 ip -n "$r" -4 route add blackhole 198.18.253.1/32 table 20220
 txn_reject prepare "$work/txn-conflict"
 ip -n "$r" -4 route show table 20220 | grep -q '^blackhole 198.18.253.1'
 ip -n "$r" -4 route del blackhole 198.18.253.1/32 table 20220
 echo TXN_FOREIGN_REFUSED
 # Compare complete namespace routing snapshots while TUN stays alive.
 ip -n "$r" -4 rule show > "$work/txn-base-rules"
 ip -n "$r" -4 route show table all > "$work/txn-base-routes"
 direct_restored() {
  lookup | grep -q 'dev labup'
  ip -n "$r" -4 rule show | cmp -s - "$work/txn-base-rules"
  ip -n "$r" -4 route show table all | cmp -s - "$work/txn-base-routes"
  request; management; kill -0 "$sb"
 }
 start_txn "$work/txn-timeout"
 echo TXN_UNARMED_REFUSED
 guard apply "$journal"
 lookup | grep -q 'dev lab-tun'; request; management
 wait "$worker"
 guard status "$journal" | grep -qx 'STATE=rolledback'
 direct_restored
 echo TXN_TIMER_ROLLBACK_OK
 start_txn "$work/txn-commit"
 guard apply "$journal"; guard commit "$journal"
 wait "$worker"
 guard status "$journal" | grep -qx 'STATE=committed'
 lookup | grep -q 'dev lab-tun'; request; management
 guard release "$journal"; direct_restored
 echo TXN_COMMIT_OK
 # Simulate interruption between route add and rule add, before applied marker.
 journal="$work/txn-partial"
 guard prepare "$journal"; guard arm "$journal"
 ip -n "$r" -4 route add 198.18.254.10/32 dev lab-tun table 20220 proto 99
 guard recover "$journal"; guard recover "$journal"
 guard status "$journal" | grep -qx 'STATE=rolledback'
 direct_restored
 echo TXN_PARTIAL_ROLLBACK_OK
fi
# One namespace-local, destination-scoped route, rule added last. No auto_route,
# no fw4 chain and no default host interception. Management never matches.
ip -n "$r" -4 route add 198.18.254.10/32 dev lab-tun table 20220
ip -n "$r" -4 rule add priority 9020 iif labdata to 198.18.254.10/32 lookup 20220
lookup | grep -q 'dev lab-tun'
request; management
grep -q 'outbound/direct' "$work/box.log"
echo DURING_TUN_OK
# A hard child failure removes its TUN. With the table empty, policy lookup
# falls through to main before the independent rollback cleans the rule.
kill -KILL "$sb"
wait "$sb" 2>/dev/null || :; sb=''
lookup | grep -q 'dev labup'
request; management; echo CHILD_FAILURE_DIRECT_OK
ip -n "$r" -4 rule del priority 9020 iif labdata to 198.18.254.10/32 lookup 20220
request; management; echo AFTER_DIRECT_OK
kill "$watcher" 2>/dev/null || :; wait "$watcher" 2>/dev/null || :; watcher=''
remove_namespaces; created=''
ip -4 rule show | cmp -s - "$work/rules-before"
ip -4 route show table all | cmp -s - "$work/routes-before"
nft list tables | cmp -s - "$work/tables-before"
[ ! -e /etc/nftables.d/0-sing-box-auto-redirect.nft ]
echo HOST_UNCHANGED
