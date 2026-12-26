#!/bin/sh
# One-destination physical trial, never the installer. Volatile procd services
# and kernel objects only. No UCI, nft/fw4, DNS, interface reassignment or boot hook.
set -eu
umask 077
die(){ printf '%s\n' "$*" >&2; exit 1; }
d=/tmp/nikas-single-tun-test
timer=nikas-single-tun-timer
worker=nikas-single-tun-box
dir=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
# shellcheck source=scripts/lib/single-trial-route.sh
. "$dir/lib/single-trial-route.sh"
[ "$(id -u)" = 0 ] || die 'Root required'
action=${1:-}
uptime_s(){ awk '{print int($1)}' /proc/uptime; }
ipv4(){ printf '%s\n' "$1" | awk -F. 'NF==4 {for(i=1;i<=4;i++) if($i !~ /^(0|[1-9][0-9]*)$/ || $i>255) exit 1; ok=1} END{if(!ok) exit 1}'; }
addresses(){
 if ! { ipv4 "$client" && ipv4 "$dest"; }; then die 'Invalid IPv4 address'; fi
 printf '%s\n' "$client" | awk -F. '$1==192 && $2==168 && $3==2 && $4>1 && $4<255 {ok=1} END{exit !ok}' || die 'Client outside dedicated test LAN'
 printf '%s\n' "$dest" | awk -F. '
  $1==0 || $1==10 || $1==127 || $1>=224 || ($1==100 && $2>=64 && $2<=127) ||
  ($1==169 && $2==254) || ($1==172 && $2>=16 && $2<=31) ||
  ($1==192 && ($2==168 || $2==0)) || ($1==198 && ($2==18 || $2==19 || $2==51)) ||
  ($1==203 && $2==0 && $3==113) {bad=1} END{exit bad}' || die 'Public test destination required'
}
service_absent(){
 list=$(ubus call service list "{\"name\":\"$1\"}") || die 'Cannot read procd'
 ! printf '%s\n' "$list" | grep -q "\"$1\"" || die 'Trial service occupied'
}
service_stop(){
 info=$(ubus call service list "{\"name\":\"$1\"}") || die 'Cannot read procd'
 if ! printf '%s\n' "$info" | grep -q "\"$1\""; then return 0; fi
 case "$1" in
  "$worker") expected="$d/config.json"; position=3;;
  "$timer") expected="$d/guard.sh"; position=1;;
  *) die 'Unexpected service';;
 esac
 actual=$(printf '%s\n' "$info" | jsonfilter -e "@['$1'].instances.run.command[$position]")
 [ "$actual" = "$expected" ] || die 'Foreign service command; do not delete'
 ubus call service delete "{\"name\":\"$1\"}" >/dev/null || die 'Cannot stop trial service'
}
service_running(){
 ubus call service list "{\"name\":\"$1\"}" | jsonfilter -e "@['$1'].instances.run.running" | grep -qx true
}
journal(){
 [ -d "$d" ] && [ ! -L "$d" ] && [ "$(stat -c '%u:%a' "$d")" = 0:700 ] || die 'Missing private trial journal'
 for f in client dest state deadline lock; do
  [ -f "$d/$f" ] && [ ! -L "$d/$f" ] || die 'Invalid journal'
 done
 client=$(cat "$d/client"); dest=$(cat "$d/dest"); addresses
 deadline=$(cat "$d/deadline")
 case "$deadline" in ''|*[!0-9]*) die 'Invalid deadline';; esac
}
lock(){ exec 9>"$d/lock"; flock -x 9; }
unlock(){ flock -u 9; exec 9>&-; }
setstate(){ printf '%s\n' "$1" >"$d/state.new"; mv -f "$d/state.new" "$d/state"; }
restore(){
 rollback_route
 service_stop "$worker"
 i=0
 while ip link show nikas-tun014 >/dev/null 2>&1; do
  i=$((i+1)); [ "$i" -le 8 ] || die 'TUN still present; inspect at console'
  sleep 1
 done
 setstate rolledback
}
preflight(){
 for cmd in ubus jsonfilter ip nft flock sing-box stat sha256sum; do command -v "$cmd" >/dev/null || die "Missing $cmd"; done
 board=$(ubus call system board)
 model=$(printf '%s\n' "$board" | jsonfilter -e '@.board_name')
 version=$(printf '%s\n' "$board" | jsonfilter -e '@.release.version')
 case "$model" in friendlyelec,nanopi-r5s|friendlyarm,nanopi-r5s) ;; *) die 'Unexpected board';; esac
 [ "$version" = 24.10.2 ] || die 'Unexpected FriendlyWrt release'
 sing-box version | grep -qx 'sing-box version 1.12.22' || die 'Unexpected sing-box version'
 [ ! -e /etc/nftables.d/0-sing-box-auto-redirect.nft ] || die 'Stale auto_redirect include'
 [ "$(cat /proc/sys/net/ipv4/ip_forward)" = 1 ] || die 'IPv4 forwarding is disabled'
 [ ! -e "$d" ] && [ ! -L "$d" ] || die 'Existing trial journal; close or inspect first'
 if ip link show nikas-tun014 >/dev/null 2>&1; then die 'Trial TUN occupied'; fi
 service_absent "$timer"; service_absent "$worker"
 ip -4 route get "$client" | grep -q 'dev br-lan' || die 'Client not on br-lan'
 ip -4 route get "$dest" from "$client" iif br-lan | grep -q 'dev eth0' || die 'Baseline transit is not eth0'
 ip -4 route get "$dest" | grep -q 'dev eth0' || die 'Host route is not eth0'
 ip -4 route get 198.18.255.1 | grep -q 'dev eth0' || die 'Trial TUN address conflicts'
 baseline
}
case "$action" in
 preflight|start)
  [ "$#" -eq 4 ] || die 'Usage: preflight|start SOURCE_PROFILE CLIENT_IPV4 TEST_IPV4'
  profile=$2; client=$3; dest=$4; addresses
  # The source of the controlling SSH session must be the trial client.
  ssh_client=${SSH_CONNECTION:-}; ssh_client=${ssh_client%% *}
  [ "$ssh_client" = "$client" ] || die 'Use SSH from designated wired test client'
  preflight
  [ "$action" = start ] || { echo SINGLE_TRIAL_PREFLIGHT_OK; exit 0; }
  mkdir -m 700 "$d"; mkdir -m 700 "$d/lib"
  cp "$0" "$d/guard.sh"; cp "$dir/lib/single-trial-route.sh" "$d/lib/"
  chmod 700 "$d/guard.sh"; chmod 600 "$d/lib/single-trial-route.sh"
  printf '%s\n' "$client" >"$d/client"; printf '%s\n' "$dest" >"$d/dest"
  : >"$d/lock"
  printf '%s\n' "$(( $(uptime_s) + 120 ))" >"$d/deadline"
  setstate prepared
  "$dir/../bin/gatewayctl" single-trial-profile "$profile" "$d/config.json"
  sing-box check -c "$d/config.json" >"$d/check.log" 2>&1 || die 'Profile validation failed; private check log retained'
  printf '%s\n' "$(( $(uptime_s) + 120 ))" >"$d/deadline"
  setstate armed
  ubus call service set "{\"name\":\"$timer\",\"instances\":{\"run\":{\"command\":[\"/bin/sh\",\"$d/guard.sh\",\"timer\"],\"respawn\":[\"3600\",\"2\",\"5\"]}}}" >/dev/null
  i=0
  until [ -f "$d/ready" ] && service_running "$timer"; do
   i=$((i+1)); [ "$i" -le 8 ] || die 'Independent timer not ready; no route added'
   sleep 1
  done
  echo SINGLE_TRIAL_ARMED
  journal; lock
  if ! { [ "$(cat "$d/state")" = armed ] && [ "$(uptime_s)" -lt "$deadline" ] && service_running "$timer"; }; then die 'Timer expired/not running'; fi
  box=$(command -v sing-box)
  case "$box" in /usr/bin/sing-box|/usr/sbin/sing-box|/bin/sing-box) ;; *) die 'Unexpected executable path';; esac
  ubus call service set "{\"name\":\"$worker\",\"instances\":{\"run\":{\"command\":[\"$box\",\"run\",\"-c\",\"$d/config.json\"]}}}" >/dev/null
  i=0
  until ip link show nikas-tun014 >/dev/null 2>&1 && service_running "$worker"; do
   i=$((i+1)); [ "$i" -le 8 ] || die 'TUN failed; independent rollback pending'
   sleep 1
  done
  if ! { [ "$(cat "$d/state")" = armed ] && [ "$(uptime_s)" -lt "$deadline" ] && service_running "$timer"; }; then die 'Timer expired/not running'; fi
  apply_route
  ip -4 route get "$dest" from "$client" iif br-lan | grep -q 'dev nikas-tun014' || die 'Candidate route mismatch'
  ip -4 route get "$dest" | grep -q 'dev eth0' || die 'Host egress changed'
  setstate applied
  unlock
  echo SINGLE_TRIAL_ACTIVE_120S_FROM_ARM
  ;;
 timer)
  journal; lock
  case "$(cat "$d/state")" in armed|applied) : >"$d/ready";; rolledback) unlock; sleep 600; exit 0;; *) die 'Unexpected timer state';; esac
  unlock
  while [ "$(uptime_s)" -lt "$deadline" ]; do sleep 1; done
  lock
  case "$(cat "$d/state")" in armed|applied) restore;; rolledback) :;; *) die 'Unexpected timer state';; esac
  unlock
  # Do not let procd respawn a completed timer into a new trial.
  sleep 600
  ;;
 status)
  journal; lock
  printf 'STATE=%s\n' "$(cat "$d/state")"
  snapshot
  printf 'RULE=%s\nROUTE=%s\n' "$rule_found" "$route_found"
  if ip link show nikas-tun014 >/dev/null 2>&1; then echo TUN_PRESENT; else echo TUN_ABSENT; fi
  ;;
 rollback)
  journal; lock
  case "$(cat "$d/state")" in prepared|armed|applied) restore;; rolledback) baseline;; *) die 'Unexpected journal state';; esac
  echo SINGLE_TRIAL_ROLLED_BACK
  ;;
 close)
  journal; lock
  [ "$(cat "$d/state")" = rolledback ] || die 'Rollback first'
  baseline
  if ip link show nikas-tun014 >/dev/null 2>&1; then die 'TUN still present'; fi
  service_stop "$timer"
  rm -f "$d/config.json" "$d/check.log"
  mv "$d" "$d.closed.$(date +%Y%m%d%H%M%S)"
  echo SINGLE_TRIAL_CLOSED
  ;;
 *) die 'Unknown action';;
esac
