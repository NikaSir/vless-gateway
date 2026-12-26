#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
# shellcheck source=scripts/lib/single-trial-route.sh
. "$repo/scripts/lib/single-trial-route.sh"
client=192.168.2.225
dest=198.18.254.10
rule='' route='' foreign=0
die(){ echo "$*" >&2; exit 1; }
ip() {
 case "$*" in
  '-4 rule show') printf '%s\n' "$rule";;
  '-4 route show table all') :;;
  '-4 route show table 20220') printf '%s\n' "$route";;
  '-4 route show table 20220 exact 198.18.254.10/32 dev nikas-tun014 proto 99 scope link') [ "$foreign" = 1 ] || printf '%s\n' "$route";;
  '-4 route add 198.18.254.10/32 dev nikas-tun014 table 20220 proto 99') route='198.18.254.10 dev nikas-tun014 proto 99 scope link';;
  '-4 rule add priority 9020 from 192.168.2.225/32 to 198.18.254.10/32 iif br-lan lookup 20220') rule='9020: from 192.168.2.225 to 198.18.254.10 iif br-lan lookup 20220';;
  '-4 rule del priority 9020 from 192.168.2.225/32 to 198.18.254.10/32 iif br-lan lookup 20220') rule=;;
  '-4 route del 198.18.254.10/32 dev nikas-tun014 table 20220 proto 99') route=;;
  *) echo "Unexpected command: $*" >&2; exit 1;;
 esac
}
baseline
apply_route
[ -n "$rule" ] && [ -n "$route" ]
rollback_route
baseline
route='blackhole foreign'; foreign=1
if (baseline); then exit 1; fi
if (rollback_route); then exit 1; fi
[ "$route" = 'blackhole foreign' ]
route=; foreign=0
rule='9020: from all lookup main'
if (rollback_route); then exit 1; fi
[ "$rule" = '9020: from all lookup main' ]
rule=
apply_route
route=
rollback_route
baseline
echo SINGLE_TRIAL_MODEL_OK
