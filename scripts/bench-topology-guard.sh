#!/bin/sh
# BENCH ONLY: actual UCI configuration bytes, private shadow directory.
# Never write /etc/config, restart network/firewall, or enable a boot service.
set -eu
umask 077
die() { echo "$*" >&2; exit 1; }
action=${1:-}; d=${2:-}; src=${3:-}
case "$action" in prepare-direct|prepare-direct-uci) profile=direct;; *) profile=mgmt;; esac
uid=$(id -u)
parent=$(dirname "$d"); name=$(basename "$d")
case "$parent" in /tmp|/root) ;; *) die 'Use private bench directory';; esac
case "$name" in nikas-topology-bench-?*) ;; *) die 'Invalid journal name';; esac
case "$name" in *[!a-zA-Z0-9_-]*) die 'Invalid journal name';; esac
[ "$d" = "$parent/$name" ] || die 'Non-canonical path'
files='network firewall dhcp dropbear uhttpd'
regular() { [ -f "$1" ] && [ ! -L "$1" ]; }
private_dir() { [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -c '%u:%a' "$1")" = "$uid:700" ]; }
source_check() {
 case "$src" in
 /etc/config)
  [ "$uid" -eq 0 ] || die 'Root required for actual snapshot'
  pending=$(uci -q changes) || die 'Cannot inspect pending UCI changes'
  [ -z "$pending" ] || die 'Pending UCI edits; resolve them before taking snapshot'
  ;;
 /tmp/nikas-topology-source-*) private_dir "$src" || die 'Private fixture source required';;
 *) die 'Source outside approved read-only scope';;
 esac
 [ "$(readlink -f "$src")" = "$src" ] || die 'Invalid source directory'
 for f in $files; do regular "$src/$f" || die "Missing or unsafe source member: $f"; done
}
hashes() { (cd "$1"; sha256sum network firewall dhcp dropbear uhttpd); }
atom() { t=$(mktemp "$d/.write.XXXXXX"); printf '%s\n' "$2" >"$t"; mv -f "$t" "$d/$1"; sync; }
copy_atomic() {
 t=$(mktemp "$d/current/.file.XXXXXX")
 cat "$1" >"$t"
 mv -f "$t" "$d/current/$2"
}
# Isolated cable-to-laptop commissioning plan, not an inline route profile.
# RFC5737 test subnet; no WAN, DHCP, forwarding, or default gateway.
make_candidate() {
 cat >"$d/candidate/network" <<'UCI'
config interface 'loopback'
 option device 'lo'
 option proto 'static'
 option ipaddr '127.0.0.1'
 option netmask '255.0.0.0'

config interface 'nikas_mgmt'
 option device 'eth0'
 option proto 'static'
 option ipaddr '192.0.2.1'
 option netmask '255.255.255.252'
 option delegate '0'

UCI
 if [ "$profile" = direct ]; then
 cat >>"$d/candidate/network" <<'UCI'
config interface 'nikas_up'
 option device 'eth1'
 option proto 'static'
 option ipaddr '198.18.254.1'
 option netmask '255.255.255.252'
 option force_link '1'
 option delegate '0'

config interface 'nikas_down'
 option device 'eth2'
 option proto 'static'
 option ipaddr '198.18.254.5'
 option netmask '255.255.255.252'
 option force_link '1'
 option delegate '0'
UCI
 else
 cat >>"$d/candidate/network" <<'UCI'
config interface 'nikas_up'
 option device 'eth1'
 option proto 'none'
 option auto '0'
 option delegate '0'

config interface 'nikas_down'
 option device 'eth2'
 option proto 'none'
 option auto '0'
 option delegate '0'
UCI
 fi
 cat >"$d/candidate/firewall" <<'UCI'
config defaults
 option input 'REJECT'
 option output 'ACCEPT'
 option forward 'REJECT'
 option synflood_protect '1'

config zone
 option name 'mgmt'
 list network 'nikas_mgmt'
 option input 'REJECT'
 option output 'ACCEPT'
 option forward 'REJECT'

config zone
 option name 'up'
 list network 'nikas_up'
 option input 'REJECT'
 option output 'ACCEPT'
 option forward 'REJECT'

config zone
 option name 'down'
 list network 'nikas_down'
 option input 'REJECT'
 option output 'ACCEPT'
 option forward 'REJECT'

config rule
 option name 'Bench laptop SSH and LuCI'
 option src 'mgmt'
 option src_ip '192.0.2.2'
 option proto 'tcp'
 option dest_port '22 80 443'
 option family 'ipv4'
 option target 'ACCEPT'

config rule
 option name 'Bench laptop ICMP'
 option src 'mgmt'
 option src_ip '192.0.2.2'
 option proto 'icmp'
 list icmp_type 'echo-request'
 option family 'ipv4'
 option target 'ACCEPT'
UCI
 if [ "$profile" = direct ]; then
 cat >>"$d/candidate/firewall" <<'UCI'

config rule 'nikas_direct_http'
 option name 'Bench direct HTTP'
 option src 'down'
 option dest 'up'
 option src_ip '198.18.254.6'
 option dest_ip '198.18.254.2'
 option proto 'tcp'
 option dest_port '8080'
 option family 'ipv4'
 option target 'ACCEPT'

config rule 'nikas_direct_icmp'
 option name 'Bench direct ICMP'
 option src 'down'
 option dest 'up'
 option src_ip '198.18.254.6'
 option dest_ip '198.18.254.2'
 option proto 'icmp'
 list icmp_type 'echo-request'
 option family 'ipv4'
 option target 'ACCEPT'
UCI
 fi
 cat >"$d/candidate/dhcp" <<'UCI'
config dnsmasq
 option port '0'

config dhcp 'nikas_mgmt'
 option interface 'nikas_mgmt'
 option ignore '1'

config dhcp 'nikas_up'
 option interface 'nikas_up'
 option ignore '1'

config dhcp 'nikas_down'
 option interface 'nikas_down'
 option ignore '1'
UCI
 if [ "$profile" = direct ]; then
  # The routed test profile explicitly disables all router advertisements and
  # DHCPv6/ND proxy services as well as DHCPv4. No default route or DNS server.
  cat >"$d/candidate/dhcp" <<'UCI'
config dnsmasq
 option port '0'

config dhcp 'nikas_mgmt'
 option interface 'nikas_mgmt'
 option ignore '1'
 option ra 'disabled'
 option dhcpv6 'disabled'
 option ndp 'disabled'

config dhcp 'nikas_up'
 option interface 'nikas_up'
 option ignore '1'
 option ra 'disabled'
 option dhcpv6 'disabled'
 option ndp 'disabled'

config dhcp 'nikas_down'
 option interface 'nikas_down'
 option ignore '1'
 option ra 'disabled'
 option dhcpv6 'disabled'
 option ndp 'disabled'
UCI
 fi
 # Preserve service auth/TLS options; actual OpenWrt UCI is used on-device.
 cat "$d/baseline/dropbear" >"$d/candidate/dropbear"
 cat "$d/baseline/uhttpd" >"$d/candidate/uhttpd"
 if [ "$src" = /etc/config ] || [ "$action" = prepare-uci ] || [ "$action" = prepare-direct-uci ]; then
  command -v uci >/dev/null || die 'Actual UCI parser required'
  # Never ask UCI to commit one of the real package names: its default
  # delta search paths can remain active even with a custom savedir.
  # Use unique private package names and reject any system collision.
  mkdir -m 700 "$d/delta" "$d/parser"
  prefix=nikas_bench_$$
  for f in $files; do
   pkg="${prefix}_$f"
   for system in /tmp/.uci /var/run/uci /etc/config; do
    [ ! -e "$system/$pkg" ] && [ ! -L "$system/$pkg" ] || die 'UCI package collision'
   done
   cat "$d/candidate/$f" >"$d/parser/$pkg"
  done
  u() { uci -q -c "$d/parser" -t "$d/delta" "$@"; }
  db="${prefix}_dropbear"; web="${prefix}_uhttpd"
  sections=$(u show "$db" | grep -c '=dropbear$' || :)
  [ "$sections" = 1 ] || die 'Nonstandard dropbear instance count; stop for review'
  sshport=$(u get "$db.@dropbear[0].Port" || :)
  case "$sshport" in ""|22) ;; *) die 'Nonstandard SSH port; stop for review';; esac
  u set "$db.@dropbear[0].Interface=nikas_mgmt"
  u commit "$db"
  [ "$(u get "$db.@dropbear[0].Interface")" = nikas_mgmt ] || die 'SSH binding verification failed'
  [ "$(u get "$web.main")" = uhttpd ] || die 'Nonstandard LuCI listener; stop for review'
  sections=$(u show "$web" | grep -c '=uhttpd$' || :)
  [ "$sections" = 1 ] || die 'Nonstandard LuCI instance count; stop for review'
  listeners=0
  for proto in http https; do
   existing=$(u get "$web.main.listen_$proto" || :)
   [ -n "$existing" ] || continue
   case "$proto" in http) port=80;; https) port=443;; esac
   for entry in $existing; do
    case "$entry" in *:"$port") ;; *) die 'Nonstandard management listener port; stop for review';; esac
   done
   u delete "$web.main.listen_$proto"
   u add_list "$web.main.listen_$proto=192.0.2.1:$port"
   listeners=$((listeners+1))
  done
  [ "$listeners" -gt 0 ] || die 'No LuCI listener'
  u commit "$web"
  for proto in http https; do
   existing=$(u get "$web.main.listen_$proto" || :)
   [ -n "$existing" ] || continue
   case "$proto" in http) port=80;; https) port=443;; esac
   [ "$existing" = "192.0.2.1:$port" ] || die 'LuCI binding verification failed'
  done
  for f in $files; do u show "${prefix}_$f" >/dev/null || die "Candidate UCI parse failed: $f"; done
  cat "$d/parser/$db" >"$d/candidate/dropbear"
  cat "$d/parser/$web" >"$d/candidate/uhttpd"
  if [ "$src" = /etc/config ]; then echo DEVICE_UCI_PARSED; else echo FIXTURE_UCI_PARSED; fi
 else
  echo FIXTURE_UCI_BYTES_ONLY
 fi
}
check() {
 private_dir "$d" || die 'Missing/private journal required'
 for f in state guard.sh lock baseline.sha256 candidate.sha256; do regular "$d/$f" || die "Invalid journal member: $f"; done
 for sub in baseline candidate current; do
  private_dir "$d/$sub" || die 'Unsafe journal subtree'
  for f in $files; do regular "$d/$sub/$f" || die "Unsafe journal file: $f"; done
 done
 hashes "$d/baseline" | cmp -s - "$d/baseline.sha256" || die 'Corrupt baseline'
 hashes "$d/candidate" | cmp -s - "$d/candidate.sha256" || die 'Corrupt candidate'
}
lock() {
 check; exec 9>"$d/lock"; flock -x 9; check
 state=$(cat "$d/state")
 case "$state" in prepared|armed|applied|rolledback|committed) ;; *) die 'Invalid state';; esac
}
unlock() { flock -u 9; exec 9>&-; }
matches() { hashes "$d/current" | cmp -s - "$d/$1.sha256"; }
known_current() {
 for f in $files; do
  if ! { cmp -s "$d/current/$f" "$d/baseline/$f" || cmp -s "$d/current/$f" "$d/candidate/$f"; }; then
   die "Foreign shadow file: $f"
  fi
 done
}
publish() {
 for f in $files; do copy_atomic "$d/$1/$f" "$f"; done
 sync
 matches "$1" || die 'Shadow verification failed'
}
recover() {
 case "$state" in
 armed|applied) known_current; publish baseline; atom state rolledback;;
 prepared|rolledback) matches baseline || die 'Unexpected baseline';;
 committed) matches candidate || die 'Unexpected committed data';;
 esac
}
case "$action" in
 prepare|prepare-uci|prepare-direct|prepare-direct-uci)
  source_check
  mkdir -m 700 "$d" || die 'Refusing existing journal'
  for sub in baseline candidate current; do mkdir -m 700 "$d/$sub"; done
  cp "$0" "$d/guard.sh"; chmod 700 "$d/guard.sh"; : >"$d/lock"
  for f in $files; do cat "$src/$f" >"$d/baseline/$f"; cat "$d/baseline/$f" >"$d/current/$f"; done
  hashes "$src" >"$d/baseline.sha256"
  hashes "$d/baseline" | cmp -s - "$d/baseline.sha256" || die 'Source changed during snapshot'
  make_candidate
  hashes "$d/candidate" >"$d/candidate.sha256"
  atom state prepared
  echo PREPARED
  ;;
 arm) lock; if ! { [ "$state" = prepared ] && matches baseline; }; then die 'Not prepared'; fi; atom state armed; echo ARMED;;
 timer)
  lock
  [ "$state" = armed ] && [ ! -e "$d/ready" ] || die 'Not armed or timer already started'
  case "$src" in 10|20|45) ;; *) die 'Invalid timer duration';; esac
  atom ready READY; unlock; sleep "$src"; lock; recover;;
 apply)
  lock
  if ! { [ "$state" = armed ] && regular "$d/ready" && grep -qx READY "$d/ready" && matches baseline; }; then die 'No armed ready timer or baseline'; fi
  publish candidate; atom state applied; echo APPLIED;;
 commit) lock; if ! { [ "$state" = applied ] && matches candidate; }; then die 'Not applied'; fi; atom state committed; echo COMMITTED;;
 recover) lock; recover; echo RECOVERED_OR_FINAL;;
 status)
  lock; printf 'STATE=%s\n' "$state"
  if matches baseline; then echo FILES=BASELINE
  elif matches candidate; then echo FILES=CANDIDATE
  else known_current; echo FILES=PARTIAL; fi;;
 host-unchanged)
  lock; source_check; hashes "$src" | cmp -s - "$d/baseline.sha256" || die 'Source files changed'
  echo SOURCE_UNCHANGED;;
 start)
  [ "$uid" -eq 0 ] && [ "$parent" = /root ] || die 'Persistent root journal required'
  command -v ubus >/dev/null; command -v jsonfilter >/dev/null
  listing=$(ubus call service list "{\"name\":\"$name\"}") || die 'Cannot inspect services'
  if printf '%s\n' "$listing" | grep -q "\"$name\""; then die 'Service already exists'; fi
  sh "$0" prepare "$d" /etc/config
  sh "$d/guard.sh" arm "$d"
  if ! ubus call service set "{\"name\":\"$name\",\"instances\":{\"timer\":{\"command\":[\"/bin/sh\",\"$d/guard.sh\",\"timer\",\"$d\",\"45\"]}}}"; then
   sh "$d/guard.sh" recover "$d"; die 'Cannot register timer'
  fi
  i=0
  until [ -f "$d/ready" ]; do
   i=$((i+1)); [ "$i" -le 8 ] || { sh "$d/guard.sh" recover "$d"; die 'Timer not ready'; }; sleep 1
  done
  running=$(ubus call service list "{\"name\":\"$name\"}" | jsonfilter -e "@['$name'].instances.timer.running")
  [ "$running" = true ] || { sh "$d/guard.sh" recover "$d"; die 'Timer is not running'; }
  if ! sh "$d/guard.sh" apply "$d"; then sh "$d/guard.sh" recover "$d"; die 'Candidate failed'; fi
  echo "BENCH_JOURNAL=$d"
  ;;
 clean-service)
  [ "$uid" -eq 0 ] && [ "$parent" = /root ] || die 'Persistent root journal required'
  lock; case "$state" in committed|rolledback) ;; *) die 'Pending guard';; esac
  ubus call service delete "{\"name\":\"$name\"}"
  ;;
 *) die 'Unknown action';;
esac
