#!/bin/sh
# Real namespace model. No host routing, physical links or provider secrets.
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
ns=nikas-single-model-$$
trap 'ip netns del "$ns" 2>/dev/null || :' EXIT
ip netns add "$ns"
ip -n "$ns" link add br-lan type dummy
ip -n "$ns" link add nikas-tun014 type dummy
ip -n "$ns" link add eth0 type dummy
for dev in br-lan nikas-tun014 eth0; do ip -n "$ns" link set "$dev" up; done
ip -n "$ns" addr add 192.168.2.1/24 dev br-lan
ip -n "$ns" addr add 198.18.255.1/30 dev nikas-tun014
ip -n "$ns" addr add 198.18.254.1/30 dev eth0
ip -n "$ns" route add default via 198.18.254.2 dev eth0
ip netns exec "$ns" sysctl -w net.ipv4.ip_forward=1 >/dev/null
# shellcheck disable=SC2016
ip netns exec "$ns" sh -eu -c '
 # shellcheck disable=SC1090
 . "$1/scripts/lib/single-trial-route.sh"
 client=192.168.2.225
 dest=198.18.254.10
 die(){ echo "$*" >&2; exit 1; }
 baseline
 ip -4 route add blackhole 198.18.253.1 table 20220
 if (baseline); then exit 1; fi
 ip -4 route del blackhole 198.18.253.1 table 20220
 ip -4 rule add priority 9020 from all lookup main
 if (baseline); then exit 1; fi
 ip -4 rule del priority 9020 from all lookup main
 apply_route
 ip -4 route get "$dest" from "$client" iif br-lan | grep -q "dev nikas-tun014"
 ip -4 route get "$dest" from 192.168.2.226 iif br-lan | grep -q "dev eth0"
 ip -4 route get 198.18.254.11 from "$client" iif br-lan | grep -q "dev eth0"
 ip -4 route get "$dest" | grep -q "dev eth0"
 rollback_route
 baseline
 ip -4 route get "$dest" from "$client" iif br-lan | grep -q "dev eth0"
 # Partial apply and vanished TUN are both recoverable.
 ip -4 route add "$dest/32" dev nikas-tun014 table 20220 proto 99
 rollback_route
 apply_route
 ip link del nikas-tun014
 ip -4 route get "$dest" from "$client" iif br-lan | grep -q "dev eth0"
 rollback_route
 baseline
 echo SINGLE_TRIAL_SCOPE_ROLLBACK_OK
 ' sh "$repo"
