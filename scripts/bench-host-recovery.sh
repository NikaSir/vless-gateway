#!/bin/sh
# BENCH ONLY: persistent filesystem-shaped target. Real /etc/config is read-only.
# No live topology apply, service reload, or automatically installed boot hook.
set -eu
umask 077
die() { echo "$*" >&2; exit 1; }
action=${1:-}; d=${2:-}; arg=${3:-}
[ -n "$d" ] || die 'Missing journal'
uid=$(id -u)
parent=$(dirname "$d"); name=$(basename "$d")
case "$parent" in /tmp|/root) ;; *) die 'Use private bench directory';; esac
case "$name" in nikas-host-recovery-bench-?*) ;; *) die 'Invalid journal name';; esac
case "$name" in *[!a-zA-Z0-9_-]*) die 'Invalid journal name';; esac
[ "$d" = "$parent/$name" ] || die 'Non-canonical path'
files='network firewall dhcp dropbear uhttpd'
target="$d/system/etc/config"
regular() { [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %h "$1")" = 1 ]; }
private_dir() { [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -c '%u:%a' "$1")" = "$uid:700" ]; }
source_check() {
 case "$arg" in
 /etc/config)
  [ "$uid" -eq 0 ] || die 'Root required for actual snapshot'
  pending=$(uci -q changes) || die 'Cannot inspect pending UCI changes'
  [ -z "$pending" ] || die 'Pending UCI edits; resolve them before taking snapshot';;
 /tmp/nikas-topology-source-*) private_dir "$arg" || die 'Private fixture source required';;
 *) die 'Source outside approved read-only scope';;
 esac
 [ "$(readlink -f "$arg")" = "$arg" ] || die 'Invalid source directory'
 for f in $files; do regular "$arg/$f" || die "Unsafe source file: $f"; done
}
metadata() { stat -c '%u:%g:%a' "$1"; }
fingerprints() {
 for f in $files; do
  printf '%s %s ' "$f" "$(metadata "$1/$f")"
  (cd "$1"; sha256sum "$f")
 done
}
atom() {
 t=$(mktemp "$d/.write.XXXXXX")
 printf '%s\n' "$2" >"$t"
 mv -f "$t" "$d/$1"
 sync
}
check() {
 private_dir "$d" || die 'Private journal required'
 for f in format state guard.sh guard.sha256 lock baseline.sha256 candidate.sha256; do regular "$d/$f" || die 'Unsafe journal member'; done
 grep -qx NIKAS_HOST_RECOVERY_BENCH_V1 "$d/format" || die 'Wrong journal format'
 (cd "$d"; sha256sum guard.sh) | cmp -s - "$d/guard.sha256" || die 'Corrupt guard'
 for sub in baseline candidate system system/etc system/etc/config; do
  private_dir "$d/$sub" || die 'Unsafe target or journal subtree'
 done
 for sub in baseline candidate system/etc/config; do
  for f in $files; do regular "$d/$sub/$f" || die "Unsafe file: $f"; done
 done
 fingerprints "$d/baseline" | cmp -s - "$d/baseline.sha256" || die 'Corrupt baseline'
 fingerprints "$d/candidate" | cmp -s - "$d/candidate.sha256" || die 'Corrupt candidate'
}
lock() {
 check; exec 9>"$d/lock"; flock -x 9; check
 state=$(cat "$d/state")
 case "$state" in prepared|armed|applied|rolledback|committed) ;; *) die 'Invalid state';; esac
}
unlock() { flock -u 9; exec 9>&-; }
matches() { fingerprints "$target" | cmp -s - "$d/$1.sha256"; }
same_file() { cmp -s "$1" "$2" && [ "$(metadata "$1")" = "$(metadata "$2")" ]; }
known_target() {
 for f in $files; do
  if ! { same_file "$target/$f" "$d/baseline/$f" || same_file "$target/$f" "$d/candidate/$f"; }; then
   die "Foreign target data or metadata: $f"
  fi
 done
}
publish() {
 for f in $files; do
  # The temporary file lives on the same filesystem as its destination.
  # Preserve original metadata; sync data before atomic publication.
  t=$(mktemp "$target/.nikas-XXXXXX")
  cp -p "$d/$1/$f" "$t"
  same_file "$d/$1/$f" "$t" || die 'Replacement metadata/content verification failed'
  sync
  mv -f "$t" "$target/$f"
  sync
 done
 matches "$1" || die 'Target verification failed'
}
recover() {
 case "$state" in
 armed|applied) known_target; publish baseline; atom state rolledback;;
 prepared|rolledback) matches baseline || die 'Unexpected baseline';;
 committed) matches candidate || die 'Unexpected committed data';;
 esac
}
case "$action" in
 prepare|prepare-uci|prepare-direct|prepare-direct-uci)
  source_check
  generator="$(dirname "$0")/bench-topology-guard.sh"
  regular "$generator" || die 'Missing topology generator'
  tmp=$(mktemp -d /tmp/nikas-topology-bench-XXXXXX); rmdir "$tmp"
  trap 'rm -rf "$tmp"' EXIT HUP INT TERM
  # Reuse the accepted candidate generator; only private package names are edited.
  sh "$generator" "$action" "$tmp" "$arg"
  mkdir -m 700 "$d" || die 'Refusing existing journal'
  for sub in baseline candidate system system/etc system/etc/config; do mkdir -m 700 "$d/$sub"; done
  cp "$0" "$d/guard.sh"; chmod 700 "$d/guard.sh"; : >"$d/lock"
  (cd "$d"; sha256sum guard.sh) >"$d/guard.sha256"
  fingerprints "$arg" >"$d/baseline.sha256"
  for f in $files; do
   cp -p "$arg/$f" "$d/baseline/$f"
   cmp -s "$d/baseline/$f" "$tmp/baseline/$f" || die 'Source changed during preparation'
   cp -p "$d/baseline/$f" "$target/$f"
   cp -p "$d/baseline/$f" "$d/candidate/$f"
   cat "$tmp/candidate/$f" >"$d/candidate/$f"
   [ "$(metadata "$d/baseline/$f")" = "$(metadata "$d/candidate/$f")" ] || die 'Candidate metadata changed'
  done
  fingerprints "$d/baseline" | cmp -s - "$d/baseline.sha256" || die 'Snapshot metadata or data changed'
  source_check
  fingerprints "$arg" | cmp -s - "$d/baseline.sha256" || die 'Source changed during snapshot'
  fingerprints "$d/candidate" >"$d/candidate.sha256"
  matches baseline || die 'Initial target mismatch'
  atom state prepared
  atom format NIKAS_HOST_RECOVERY_BENCH_V1
  echo HOST_RECOVERY_PREPARED
  ;;
 arm) lock; if ! { [ "$state" = prepared ] && matches baseline; }; then die 'Not prepared'; fi; atom state armed; echo ARMED;;
 timer)
  lock
  [ "$state" = armed ] && [ ! -e "$d/ready" ] || die 'Not armed or timer already started'
  case "$arg" in 10|45|60) ;; *) die 'Invalid duration';; esac
  atom ready READY; unlock; sleep "$arg"; lock; recover;;
 apply)
  lock
  if ! { [ "$state" = armed ] && regular "$d/ready" && grep -qx READY "$d/ready" && matches baseline; }; then die 'No armed ready timer or baseline'; fi
  publish candidate; atom state applied; echo APPLIED;;
 commit) lock; if ! { [ "$state" = applied ] && matches candidate; }; then die 'Not applied'; fi; atom state committed; echo COMMITTED;;
 recover-boot) lock; recover; echo BOOT_RECOVERY_CHECKED;;
 status)
  lock; printf 'STATE=%s\n' "$state"
  if matches baseline; then echo FILES=BASELINE
  elif matches candidate; then echo FILES=CANDIDATE
  else known_target; echo FILES=PARTIAL; fi;;
 source-unchanged)
  lock; source_check; fingerprints "$arg" | cmp -s - "$d/baseline.sha256" || die 'Source changed'
  echo SOURCE_UNCHANGED;;
 start)
  [ "$uid" -eq 0 ] && [ "$parent" = /root ] || die 'Persistent root journal required'
  command -v ubus >/dev/null; command -v jsonfilter >/dev/null
  listing=$(ubus call service list "{\"name\":\"$name\"}") || die 'Cannot inspect services'
  if printf '%s\n' "$listing" | grep -q "\"$name\""; then die 'Service already exists'; fi
  sh "$0" prepare "$d" /etc/config
  sh "$d/guard.sh" arm "$d"
  if ! ubus call service set "{\"name\":\"$name\",\"instances\":{\"timer\":{\"command\":[\"/bin/sh\",\"$d/guard.sh\",\"timer\",\"$d\",\"45\"]}}}"; then
   sh "$d/guard.sh" recover-boot "$d"; die 'Cannot register timer'
  fi
  i=0
  until [ -f "$d/ready" ]; do
   i=$((i+1)); [ "$i" -le 8 ] || { sh "$d/guard.sh" recover-boot "$d"; die 'Timer not ready'; }; sleep 1
  done
  running=$(ubus call service list "{\"name\":\"$name\"}" | jsonfilter -e "@['$name'].instances.timer.running")
  [ "$running" = true ] || { sh "$d/guard.sh" recover-boot "$d"; die 'Timer is not running'; }
  if ! sh "$d/guard.sh" apply "$d"; then sh "$d/guard.sh" recover-boot "$d"; die 'Candidate failed'; fi
  echo "BENCH_JOURNAL=$d";;
 clean-service)
  [ "$uid" -eq 0 ] && [ "$parent" = /root ] || die 'Persistent root journal required'
  lock; case "$state" in committed|rolledback) ;; *) die 'Pending guard';; esac
  ubus call service delete "{\"name\":\"$name\"}";;
 *) die 'Unknown action';;
esac
