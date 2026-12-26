#!/bin/sh
# Real policy-route transaction for the private bench namespace ONLY.
# No host, UCI, fw4, physical interfaces, or external traffic.
set -eu
umask 077
die() { echo "$*" >&2; exit 1; }
action=${1:-}; d=${2:-}
ns=$(ip netns identify "$$" 2>/dev/null || :)
case "$ns" in nikas-lab-r-*) ;; *) die 'Refusing non-lab namespace';; esac
suffix=${ns#nikas-lab-r-}
case "$suffix" in ''|*[!0-9]*) die 'Refusing non-lab namespace';; esac
identity=$(readlink /proc/self/ns/net)
[ "$identity" != "$(readlink /proc/1/ns/net)" ] || die 'Refusing non-lab namespace'
case "$d" in /tmp/*/txn-*) ;; *) die 'Invalid bench journal path';; esac
pdir=$(dirname "$d")
[ "$(readlink -f "$pdir")" = "$pdir" ] || die 'Non-canonical journal parent'
[ "$(stat -c '%u:%a' "$pdir")" = '0:700' ] || die 'Private root-owned parent required'
# Fixed bench resources, never arbitrary user-supplied route commands.
target=198.18.254.10/32
table=20220
priority=9020
snapshot() {
 rules=$(ip -4 rule show)
 routes=$(ip -4 route show table all)
 rule=$(printf '%s\n' "$rules" | awk '$1=="9020:"')
 route=$(printf '%s\n' "$routes" | awk '/(^| )table 20220( |$)/')
 if [ -n "$rule" ]; then
  printf '%s\n' "$rule" | grep -Exq '9020:[[:space:]]+from all to 198\.18\.254\.10(/32)? iif labdata lookup 20220' &&
   [ "$(printf '%s\n' "$rule" | wc -l)" -eq 1 ] || die 'Foreign rule at bench priority'
 fi
 if [ -n "$route" ]; then
  # Ask iproute2 to filter the actual kernel attributes instead of assuming
  # one textual ordering of table, protocol, scope and link flags.
  owned=$(ip -4 route show table "$table" exact "$target" dev lab-tun proto 99 scope link)
  if ! { [ -n "$owned" ] && [ "$(printf '%s\n' "$owned" | wc -l)" -eq 1 ] &&
         [ "$(printf '%s\n' "$route" | wc -l)" -eq 1 ]; }; then
   printf 'Unexpected bench route: %s\n' "$route" >&2
   die 'Foreign route in bench table'
  fi
 fi
}
baseline() { snapshot; [ -z "$rule" ] && [ -z "$route" ] || die 'Bench route resources occupied'; }
candidate() { snapshot; [ -n "$rule" ] && [ -n "$route" ] || die 'Candidate incomplete'; }
atom() { t=$(mktemp "$d/.state.XXXXXX"); printf '%s\n' "$2" >"$t"; mv -f "$t" "$d/$1"; sync; }
lock() {
 [ -d "$d" ] && [ ! -L "$d" ] && [ "$(stat -c '%u:%a' "$d")" = '0:700' ] || die 'Invalid bench journal'
 for f in identity state lock; do [ -f "$d/$f" ] && [ ! -L "$d/$f" ] || die 'Invalid journal member'; done
 [ "$(cat "$d/identity")" = "$ns $identity" ] || die 'Namespace identity changed'
 exec 9>"$d/lock"
 flock -x 9
 state=$(cat "$d/state")
 case "$state" in prepared|armed|applied|rolledback|committed|released) ;; *) die 'Invalid state';; esac
}
unlock() { flock -u 9; exec 9>&-; }
remove_candidate() {
 snapshot
 # Remove the matching policy rule first so traffic falls back to main.
 if [ -n "$rule" ]; then ip -4 rule del priority "$priority" iif labdata to "$target" lookup "$table"; fi
 if [ -n "$route" ]; then ip -4 route del "$target" dev lab-tun table "$table" proto 99; fi
 baseline
}
recover() {
 case "$state" in
 armed|applied) remove_candidate; atom state rolledback;;
 prepared|rolledback|released) baseline;;
 committed) candidate;;
 esac
}
case "$action" in
 prepare)
  ip link show labdata >/dev/null
  ip link show lab-tun >/dev/null
  baseline
  mkdir -m 700 "$d"
  : >"$d/lock"
  atom identity "$ns $identity"
  atom state prepared
  ;;
 arm)
  lock; [ "$state" = prepared ] || die 'Not prepared'; baseline; atom state armed;;
 timer)
  lock; [ "$state" = armed ] && [ ! -e "$d/ready" ] || die 'Timer already started or not armed'
  case ${3:-} in 10|20) ;; *) die 'Invalid bench timer';; esac
  atom ready READY; unlock
  sleep "$3"
  lock; recover;;
 apply)
  lock
  if ! { [ "$state" = armed ] && [ -f "$d/ready" ] && [ ! -L "$d/ready" ] && grep -qx READY "$d/ready"; }; then die 'Not armed with ready timer'; fi
  baseline
  ip -4 route add "$target" dev lab-tun table "$table" proto 99
  ip -4 rule add priority "$priority" iif labdata to "$target" lookup "$table"
  candidate; atom state applied;;
 recover) lock; recover;;
 commit) lock; [ "$state" = applied ] || die 'Not applied'; candidate; atom state committed;;
 release) lock; [ "$state" = committed ] || die 'Not committed'; remove_candidate; atom state released;;
 status) lock; printf 'STATE=%s\n' "$state"; snapshot; printf 'RULE=%s\nROUTE=%s\n' "$rule" "$route";;
 *) die 'Unknown action';;
esac
