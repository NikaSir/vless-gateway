#!/bin/sh
# BENCH ONLY. No UCI, network, firewall, service configuration or real recovery
# file is touched. The journal only controls its own literal synthetic payload.
set -eu
umask 077
die() { echo "$*" >&2; exit 1; }
action=${1:-}; d=${2:-}
[ -n "$d" ] || die 'Usage: bench-rollback-guard.sh ACTION DIRECTORY [SECONDS]'
parent=$(dirname "$d"); name=$(basename "$d")
case "$parent" in /tmp|/root) ;; *) die 'Use a direct child of /tmp or /root';; esac
case "$name" in nikas-rollback-bench-?*) ;; *) die 'Invalid bench directory name';; esac
case "$name" in *[!a-zA-Z0-9_-]*) die 'Invalid bench directory name';; esac
[ "$d" = "$parent/$name" ] || die 'Non-canonical path'
uid=$(id -u)
regular() { [ -f "$1" ] && [ ! -L "$1" ]; }
atom() {
 t=$(mktemp "$d/.write.XXXXXX")
 printf '%s\n' "$2" > "$t"
 mv -f "$t" "$d/$1"
 # Journal and payload must be durable before a subsequent state is published.
 sync
}
check() {
 [ -d "$d" ] && [ ! -L "$d" ] || die 'Missing/private directory required'
 [ "$(stat -c '%u:%a' "$d")" = "$uid:700" ] || die 'Unexpected journal owner or mode'
 for f in format baseline current state guard.sh lock; do
  regular "$d/$f" || die "Invalid journal member: $f"
 done
 grep -qx NIKAS_BENCH_ROLLBACK_V1 "$d/format" || die 'Wrong journal format'
 if ! { grep -qx BASELINE "$d/baseline" && [ "$(wc -c < "$d/baseline")" -eq 9 ]; }; then die 'Baseline invalid; recovery refused'; fi
}
lock() {
 check
 exec 9>"$d/lock"
 flock -x 9
 check
 state=$(cat "$d/state")
 case "$state" in prepared|armed|applied|rolledback|committed) ;; *) die 'Invalid journal state';; esac
}
unlock() { flock -u 9; exec 9>&-; }
recovery() {
 case "$state" in
  armed|applied)
   atom current BASELINE
   cmp -s "$d/baseline" "$d/current" || die 'Recovery verification failed'
   atom state rolledback
   ;;
  prepared|rolledback)
   cmp -s "$d/baseline" "$d/current" || die 'Unexpected unarmed payload'
   ;;
  committed) grep -qx CANDIDATE "$d/current" || die 'Committed payload changed';;
 esac
}
case "$action" in
 prepare)
  mkdir -m 700 "$d" || die 'Refusing existing directory'
  cp "$0" "$d/guard.sh"
  chmod 700 "$d/guard.sh"
  : > "$d/lock"
  atom baseline BASELINE
  atom current BASELINE
  atom state prepared
  atom format NIKAS_BENCH_ROLLBACK_V1
  echo PREPARED
  ;;
 arm)
  lock
  [ "$state" = prepared ] || die 'Only a new journal may be armed'
  atom state armed
  echo ARMED
  ;;
 timer)
  seconds=${3:-}
  case "$seconds" in 10|20|30|60) ;; *) die 'Invalid timer duration';; esac
  lock
  [ "$state" = armed ] && [ ! -e "$d/ready" ] || die 'Timer already started or not armed'
  atom ready READY
  unlock
  sleep "$seconds"
  lock
  recovery
  echo TIMER_FINISHED
  ;;
 apply)
  lock
  if ! { [ "$state" = armed ] && regular "$d/ready" && grep -qx READY "$d/ready"; }; then die 'No armed ready timer'; fi
  atom current CANDIDATE
  atom state applied
  echo APPLIED
  ;;
 recover)
  lock
  recovery
  echo RECOVERED_OR_FINAL
  ;;
 commit)
  lock
  if ! { [ "$state" = applied ] && grep -qx CANDIDATE "$d/current"; }; then die 'Only applied candidate may be committed'; fi
  atom state committed
  echo COMMITTED
  ;;
 status)
  lock
  printf 'STATE=%s\n' "$state"
  if grep -qx BASELINE "$d/current"; then echo PAYLOAD=BASELINE
  elif grep -qx CANDIDATE "$d/current"; then echo PAYLOAD=CANDIDATE
  else die 'Invalid payload'; fi
  ;;
 start)
  [ "$uid" = 0 ] || die 'Root required for procd'
  case "$parent" in /root) ;; *) die 'Persistent /root bench directory required';; esac
  command -v ubus >/dev/null
  command -v jsonfilter >/dev/null
  listing=$(ubus call service list "{\"name\":\"$name\"}") || die 'Could not inspect service registry'
  if printf '%s\n' "$listing" | grep -q "\"$name\""; then die 'Service already exists'; fi
  sh "$0" prepare "$d"
  sh "$d/guard.sh" arm "$d"
  # procd owns the worker independently of the SSH/session that registers it.
  if ! ubus call service set "{\"name\":\"$name\",\"instances\":{\"timer\":{\"command\":[\"/bin/sh\",\"$d/guard.sh\",\"timer\",\"$d\",\"20\"]}}}"; then
   sh "$d/guard.sh" recover "$d"
   die 'Could not register timer'
  fi
  i=0
  until [ -f "$d/ready" ]; do
   i=$((i+1)); [ "$i" -le 8 ] || { sh "$d/guard.sh" recover "$d"; die 'Timer not ready'; }
   sleep 1
  done
  running=$(ubus call service list "{\"name\":\"$name\"}" | jsonfilter -e "@['$name'].instances.timer.running")
  [ "$running" = true ] || { sh "$d/guard.sh" recover "$d"; die 'Timer not running'; }
  if ! sh "$d/guard.sh" apply "$d"; then
   sh "$d/guard.sh" recover "$d"
   die 'Candidate rejected'
  fi
  printf 'BENCH_JOURNAL=%s\n' "$d"
  ;;
 clean-service)
  [ "$uid" = 0 ] || die 'Root required for procd'
  lock
  case "$state" in committed|rolledback) ;; *) die 'Refusing to stop a pending guard';; esac
  ubus call service delete "{\"name\":\"$name\"}"
  ;;
 *) die 'Unknown action';;
esac
