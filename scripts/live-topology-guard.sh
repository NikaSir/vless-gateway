#!/bin/sh
# Explicitly authorized isolated commissioning ONLY; never part of normal installer.
# Live writes require local physical console, disconnected ethernet, boot hook
# and registered independent procd timer. Fixture mode cannot access /etc/config.
set -eu
set -f
umask 077
die() { echo "$*" >&2; exit 1; }
action=${1:-}; d=${2:-}; arg=${3:-}
[ -n "$d" ] || die 'Missing journal'
uid=$(id -u)
files='network firewall dhcp dropbear uhttpd'
service=nikas-live-topology-guard
hook=/etc/init.d/nikas-live-topology-guard
link=/etc/rc.d/S05nikas-live-topology-guard
case "$d" in
 /root/nikas-live-topology) mode=live; target=/etc/config; [ "$uid" -eq 0 ] || die 'Live root required';;
 /tmp/nikas-live-fixture-?*)
  case "${d#/tmp/}" in *[!a-zA-Z0-9_-]*) die 'Invalid fixture path';; esac
  mode=fixture; target="$d/system/etc/config";;
 *) die 'Invalid fixed live or private fixture journal';;
esac
regular() { [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %h "$1")" = 1 ]; }
absent() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
private_dir() { [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -c '%u:%a' "$1")" = "$uid:700" ]; }
metadata() { stat -c '%u:%g:%a' "$1"; }
fingerprints() {
 for f in $files; do
  printf '%s %s ' "$f" "$(metadata "$1/$f")"
  (cd "$1"; sha256sum "$f")
 done
}
same_file() { cmp -s "$1" "$2" && [ "$(metadata "$1")" = "$(metadata "$2")" ]; }
atom() {
 t=$(mktemp "$d/.write.XXXXXX")
 printf '%s\n' "$2" >"$t"; mv -f "$t" "$d/$1"; sync
}
no_staged() {
 [ "$mode" = live ] || return 0
 pending=$(uci -q changes) || die 'Cannot inspect staged UCI edits'
 [ -z "$pending" ] || die 'Pending UCI edits; resolve them at console'
}
local_console() {
 [ -z "${SSH_CONNECTION:-}${SSH_TTY:-}${SSH_CLIENT:-}" ] || die 'Local physical console required, not SSH'
 device=$(tty) || die 'Interactive physical console required'
 case "$device" in /dev/ttyFIQ0|/dev/tty[1-6]) ;; *) die 'Unverified console tty';; esac
}
no_link() {
 info=$(ethtool "$1") || die "Cannot inspect link $1"
 printf '%s\n' "$info" | grep -Eq '^[[:space:]]*Link detected: no[[:space:]]*$' || die "Disconnect physical cable $1"
}
board_check() {
 board=$(ubus call system board) || die 'Cannot inspect board'
 [ "$(printf '%s\n' "$board" | jsonfilter -e '@.board_name')" = friendlyelec,nanopi-r5s ] || die 'Unexpected board'
 [ "$(printf '%s\n' "$board" | jsonfilter -e '@.model')" = 'FriendlyElec NanoPi R5S LTS' ] || die 'Unexpected model'
 [ "$(printf '%s\n' "$board" | jsonfilter -e '@.release.version')" = 24.10.2 ] || die 'Unexpected release'
 [ "$(printf '%s\n' "$board" | jsonfilter -e '@.release.revision')" = r28739-d9340319c6 ] || die 'Unexpected revision'
 expect0=$(readlink -f /sys/class/net/eth0/device)
 expect1=$(readlink -f /sys/class/net/eth1/device)
 expect2=$(readlink -f /sys/class/net/eth2/device)
 case "$expect0" in */fe2a0000.ethernet) ;; *) die 'Unexpected eth0 path';; esac
 case "$expect1" in */0000:01:00.0) ;; *) die 'Unexpected eth1 path';; esac
 case "$expect2" in */0001:11:00.0) ;; *) die 'Unexpected eth2 path';; esac
 mac0=$(ethtool -P eth0 | awk '/Permanent address:/ {print $3}')
 mac1=$(ethtool -P eth1 | awk '/Permanent address:/ {print $3}')
 mac2=$(ethtool -P eth2 | awk '/Permanent address:/ {print $3}')
 for address in "$mac0" "$mac1" "$mac2"; do
  printf '%s\n' "$address" | grep -Eq '^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$' || die 'Permanent MAC missing'
  [ "$address" != 00:00:00:00:00:00 ] || die 'Invalid permanent MAC'
 done
 [ "$mac0" != "$mac1" ] && [ "$mac0" != "$mac2" ] && [ "$mac1" != "$mac2" ] || die 'Permanent MAC collision'
}
offline() { for port in eth0 eth1 eth2; do no_link "$port"; done; }
baseline_shape() {
 [ "$(uci -q get network.wan.device)" = eth0 ] || die 'Unexpected WAN configuration'
 [ "$(uci -q get network.wan6.device)" = eth0 ] || die 'Unexpected WAN6 configuration'
 [ "$(uci -q get network.lan.device)" = br-lan ] || die 'Unexpected LAN configuration'
 [ "$(uci -q get network.lan.proto)" = static ] || die 'Unexpected LAN protocol'
 lan_ip=$(uci -q get network.lan.ipaddr) || die 'Missing original LAN address'
 printf '%s\n' "$lan_ip" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || die 'Unexpected LAN address'
 [ "$lan_ip" != 192.0.2.1 ] || die 'Candidate address already in use'
 [ "$(uci -q get network.lan.netmask)" = 255.255.255.0 ] || die 'Unexpected LAN mask'
 [ "$(uci -q get network.@device[1].name)" = br-lan ] || die 'Unexpected bridge'
 [ "$(uci -q get network.@device[1].ports)" = 'eth1 eth2' ] || die 'Unexpected LAN ports'
}
live_preflight() {
 [ "$mode" = live ] || die 'Physical live activation only'
 local_console
 for cmd in ubus jsonfilter ethtool uci fw4 nft ip timeout flock sha256sum sync; do command -v "$cmd" >/dev/null || die "Missing $cmd"; done
 [ -x /sbin/reboot ] || die 'Missing recovery reboot command'
 timeout -k 1 2 true || die 'Required bounded timeout unavailable'
 board_check; offline; no_staged; baseline_shape
 timeout -k 2 15 fw4 check >/dev/null || die 'Original firewall configuration failed validation'
 [ "$(readlink -f /etc/config)" = /etc/config ] || die 'Unsafe configuration directory'
 for f in $files; do
  regular "$target/$f" || die "Unsafe config $f"
  [ "$(stat -c %u "$target/$f")" = 0 ] || die 'Non-root source file'
  absent "$target/.nikas-live-recovery-$f" || die 'Unrelated staging path exists'
 done
 for svc in network firewall dnsmasq odhcpd dropbear uhttpd; do
  [ -x "/etc/init.d/$svc" ] || die "Missing service $svc"
 done
 # The persistent recovery must be scheduled earlier than host network services.
 for svc in network firewall dropbear uhttpd; do
  # Glob expansion is otherwise disabled so SSH_CONNECTION parsing is literal.
  set +f; set -- /etc/rc.d/S*"$svc"; set -f
  [ "$#" -eq 1 ] && [ -L "$1" ] || die "Unexpected init order: $svc"
  priority=${1#/etc/rc.d/S}; priority=${priority%"$svc"}
  case "$priority" in [0-9][0-9]) ;; *) die "Invalid init order: $svc";; esac
  [ "$priority" -gt 5 ] || die "Recovery must precede $svc"
 done
 echo LIVE_PREFLIGHT_OK
}
hook_ok() {
 regular "$hook" && [ "$(stat -c '%u:%a' "$hook")" = 0:755 ] && [ -L "$link" ] &&
 [ "$(readlink -f "$link")" = "$hook" ] &&
 (cd "$(dirname "$hook")"; sha256sum "$(basename "$hook")") | cmp -s - "$d/boot.sha256"
}
timer_running() {
 info=$(ubus call service list "{\"name\":\"$service\"}") || return 1
 running=$(printf '%s\n' "$info" | jsonfilter -e "@['$service'].instances.timer.running")
 threshold=$(printf '%s\n' "$info" | jsonfilter -e "@['$service'].instances.timer.respawn.threshold")
 delay=$(printf '%s\n' "$info" | jsonfilter -e "@['$service'].instances.timer.respawn.timeout")
 retries=$(printf '%s\n' "$info" | jsonfilter -e "@['$service'].instances.timer.respawn.retry")
 [ "$running" = true ] && [ "$threshold" = 3600 ] && [ "$delay" = 2 ] && [ "$retries" = 5 ]
}
monotonic() { awk '{print int($1)}' /proc/uptime; }
deadline_ok() {
 regular "$d/ready" || return 1
 expiry=$(cat "$d/ready")
 case "$expiry" in ''|*[!0-9]*) return 1;; esac
 [ "$(monotonic)" -lt "$expiry" ]
}
check() {
 private_dir "$d" || die 'Private journal required'
 for f in format profile profile.sha256 state guard.sh guard.sha256 lock baseline.sha256 candidate.sha256; do regular "$d/$f" || die 'Bad journal member'; done
 (cd "$d"; sha256sum profile) | cmp -s - "$d/profile.sha256" || die 'Corrupt profile'
 profile=$(cat "$d/profile")
 case "$profile" in mgmt|direct) ;; *) die 'Invalid journal profile';; esac
 grep -qx "NIKAS_LIVE_TOPOLOGY_V2_${mode}_$profile" "$d/format" || die 'Wrong journal format'
 (cd "$d"; sha256sum guard.sh) | cmp -s - "$d/guard.sha256" || die 'Corrupt guard'
 for sub in baseline candidate; do
  private_dir "$d/$sub" || die 'Unsafe journal subtree'
  for f in $files; do regular "$d/$sub/$f" || die 'Unsafe snapshot file'; done
 done
 if [ "$mode" = fixture ]; then
  for sub in system system/etc system/etc/config; do private_dir "$d/$sub" || die 'Unsafe fixture tree'; done
 else
  [ "$(readlink -f "$target")" = /etc/config ] || die 'Unsafe live target'
  if ! { regular "$d/boot.sha256" && regular "$d/boot-before"; }; then die 'Missing boot evidence'; fi
 fi
 for f in $files; do regular "$target/$f" || die "Unsafe target file $f"; done
 fingerprints "$d/baseline" | cmp -s - "$d/baseline.sha256" || die 'Corrupt baseline'
 fingerprints "$d/candidate" | cmp -s - "$d/candidate.sha256" || die 'Corrupt candidate'
}
lock() {
 check; exec 9>"$d/lock"; flock -x 9; check
 state=$(cat "$d/state")
 case "$state" in prepared|armed|applying|applied|restoring|reboot-pending|rolledback|committed) ;; *) die 'Invalid state';; esac
}
unlock() { flock -u 9; exec 9>&-; }
matches() { fingerprints "$target" | cmp -s - "$d/$1.sha256"; }
known_target() {
 for f in $files; do
  if ! { same_file "$target/$f" "$d/baseline/$f" || same_file "$target/$f" "$d/candidate/$f"; }; then die "Foreign data or metadata: $f"; fi
 done
}
publish() {
 for f in $files; do
  # A durable prefix marks the exact temporary paths owned by this transaction.
  t="$target/.nikas-live-recovery-$f"
  if ! absent "$t"; then
   regular "$t" && [ "$(stat -c %u "$t")" = "$uid" ] || die 'Unsafe pending replacement'
   rm "$t"
  fi
  (set -C; : >"$t") || die 'Cannot create private replacement'
  cp -p "$d/$1/$f" "$t"
  same_file "$d/$1/$f" "$t" || die 'Replacement verification failed'
  sync; mv -f "$t" "$target/$f"; sync
 done
 matches "$1" || die 'Target verification failed'
}
recover_files() {
 no_staged; known_target; atom state restoring; publish baseline
}
runtime_rollback() {
 # No reboot for a never-applied pristine baseline, but persistent state must close.
 case "$state" in
 prepared) matches baseline || die 'Unexpected baseline'; atom state rolledback; return;;
 rolledback) matches baseline || die 'Unexpected baseline'; return;;
 committed) [ "${explicit:-no}" = yes ] || { matches candidate || die 'Unexpected committed data'; return; };;
 armed) if matches baseline; then atom state rolledback; return; fi;;
 reboot-pending) matches baseline || die 'Unexpected restored baseline';;
 applying|applied|restoring) ;;
 esac
 if [ "$state" != reboot-pending ]; then recover_files; atom state reboot-pending; fi
 echo BASELINE_RESTORED_REBOOT_PENDING
 if [ "$mode" = live ]; then unlock; timeout -k 5 15 /sbin/reboot || die 'Baseline restored; reboot from physical console'; fi
}
boot_recover() {
 if [ "$mode" = live ]; then
  old=$(cat "$d/boot-before")
  now=$(cat /proc/sys/kernel/random/boot_id)
  [ -n "$old" ] && [ -n "$now" ] && [ "$old" != "$now" ] || die 'Not a new boot'
 fi
 case "$state" in
 armed|applying|applied|restoring) recover_files; atom state rolledback;;
 reboot-pending) matches baseline || die 'Unexpected restored baseline'; atom state rolledback;;
 prepared|rolledback) matches baseline || die 'Unexpected baseline';;
 committed) matches candidate || die 'Unexpected committed data';;
 esac
 if [ "$mode" = live ]; then atom boot-seen "$now"; fi
 echo LIVE_BOOT_RECOVERY_CHECKED
}
runtime_validate() {
 routes4=$(ip -4 route show default) || die 'Cannot inspect IPv4 route'
 routes6=$(ip -6 route show default) || die 'Cannot inspect IPv6 route'
 [ -z "$routes4" ] && [ -z "$routes6" ] || die 'Unexpected default route'
 ip -4 addr show dev eth0 | grep -q 'inet 192\.0\.2\.1/30 ' || die 'Management address not configured'
 timeout -k 2 15 fw4 check >/dev/null || die 'Firewall check failed'
 nft list table inet fw4 >/dev/null || die 'Runtime firewall missing'
 rules=$(nft list chain inet fw4 input_mgmt) || die 'Management firewall chain missing'
 printf '%s\n' "$rules" | grep -F 'Bench laptop SSH and LuCI' >/dev/null || die 'Management firewall rule missing'
 dispatch=$(nft list chain inet fw4 input) || die 'Firewall input chain missing'
 printf '%s\n' "$dispatch" | grep -E 'iifname "eth0" jump input_mgmt' >/dev/null || die 'Management firewall interface missing'
 if [ "$profile" = direct ]; then
  ip -4 addr show dev eth1 | grep -q 'inet 198\.18\.254\.1/30 ' || die 'Upstream test address missing'
  ip -4 addr show dev eth2 | grep -q 'inet 198\.18\.254\.5/30 ' || die 'Downstream test address missing'
  [ "$(cat /proc/sys/net/ipv4/ip_forward)" = 1 ] || die 'IPv4 forwarding disabled'
  forward_rules=$(nft list chain inet fw4 forward_down) || die 'DIRECT forward chain missing'
  printf '%s\n' "$forward_rules" | grep -F 'Bench direct HTTP' | grep -F '198.18.254.6' | grep -F '198.18.254.2' | grep -F '8080' >/dev/null || die 'Scoped DIRECT HTTP rule missing'
  printf '%s\n' "$forward_rules" | grep -F 'Bench direct ICMP' | grep -F '198.18.254.6' | grep -F '198.18.254.2' >/dev/null || die 'Scoped DIRECT ICMP rule missing'
  fwd=$(nft list chain inet fw4 forward) || die 'Forward dispatch missing'
  printf '%s\n' "$fwd" | grep -E 'iifname "eth2" jump forward_down' >/dev/null || die 'DIRECT ingress dispatch missing'
  all_rules=$(nft list table inet fw4) || die 'Cannot inspect live firewall'
  if printf '%s\n' "$all_rules" | grep -Eq '(^|[[:space:]])(masquerade|snat)([[:space:]]|$)'; then
   die 'Unexpected NAT rule in isolated DIRECT trial'
  fi
 fi
}
fresh_management() {
 [ -n "${SSH_CONNECTION:-}" ] && [ -n "${SSH_TTY:-}" ] || die 'Fresh management SSH required'
 # Intentional word splitting; globbing is disabled above.
 # shellcheck disable=SC2086
 set -- $SSH_CONNECTION
 [ "$#" -eq 4 ] && [ "$1" = 192.0.2.2 ] && [ "$3" = 192.0.2.1 ] && [ "$4" = 22 ] || die 'Not fresh management SSH'
 ip -4 route get 192.0.2.2 | grep -Eq '(^| )dev eth0( |$)' || die 'Wrong management route'
 no_link eth1; no_link eth2
 runtime_validate
}
restart_services() {
 timeout -k 2 15 fw4 check >/dev/null || return 1
 for svc in network firewall dnsmasq odhcpd dropbear uhttpd; do
  timeout -k 5 25 "/etc/init.d/$svc" restart 9>&- || return 1
 done
 i=0
 until ip -4 addr show dev eth0 | grep -q 'inet 192\.0\.2\.1/30 '; do
  i=$((i+1)); [ "$i" -le 12 ] || return 1; sleep 1
 done
 runtime_validate
}
case "$action" in
 preflight) live_preflight;;
 prepare-live|prepare-live-direct|prepare-fixture|prepare-fixture-uci|prepare-fixture-direct|prepare-fixture-direct-uci)
  case "$action:$mode" in
   prepare-live:live|prepare-live-direct:live) live_preflight; source=/etc/config;;
   prepare-fixture:fixture|prepare-fixture-uci:fixture|prepare-fixture-direct:fixture|prepare-fixture-direct-uci:fixture) source=$arg;;
   *) die 'Mode mismatch';;
  esac
  case "$action" in *-direct|*-direct-uci) profile=direct;; *) profile=mgmt;; esac
  generator="$(dirname "$0")/bench-host-recovery.sh"; regular "$generator" || die 'Missing snapshot generator'
  tmp=$(mktemp -d /tmp/nikas-host-recovery-bench-XXXXXX); rmdir "$tmp"
  trap 'rm -rf "$tmp"' EXIT HUP INT TERM
  case "$action" in
   prepare-live-direct|prepare-fixture-direct) generator_action=prepare-direct;;
   prepare-fixture-direct-uci) generator_action=prepare-direct-uci;;
   prepare-fixture-uci) generator_action=prepare-uci;;
   *) generator_action=prepare;;
  esac
  sh "$generator" "$generator_action" "$tmp" "$source"
  mkdir -m 700 "$d" || die 'Existing journal; inspect and close before another trial'
  for sub in baseline candidate; do mkdir -m 700 "$d/$sub"; done
  cp "$0" "$d/guard.sh"; chmod 700 "$d/guard.sh"; : >"$d/lock"
  (cd "$d"; sha256sum guard.sh) >"$d/guard.sha256"
  cp "$tmp/baseline.sha256" "$tmp/candidate.sha256" "$d/"
  for f in $files; do cp -p "$tmp/baseline/$f" "$d/baseline/$f"; cp -p "$tmp/candidate/$f" "$d/candidate/$f"; done
  if [ "$mode" = fixture ]; then
   for sub in system system/etc system/etc/config; do mkdir -m 700 "$d/$sub"; done
   for f in $files; do cp -p "$d/baseline/$f" "$target/$f"; done
  else
   boot_src="$(dirname "$0")/live-topology-init"
   regular "$boot_src" || die 'Missing persistent boot handler'
   cp "$boot_src" "$d/live-topology-init"; chmod 700 "$d/live-topology-init"
   cat /proc/sys/kernel/random/boot_id >"$d/boot-before"
   printf '%s  %s\n' "$(sha256sum "$d/live-topology-init" | awk '{print $1}')" "$(basename "$hook")" >"$d/boot.sha256"
   no_staged
  fi
  matches baseline || die 'Source changed during preparation'
  atom profile "$profile"; (cd "$d"; sha256sum profile) >"$d/profile.sha256"
  atom state prepared; atom format "NIKAS_LIVE_TOPOLOGY_V2_${mode}_$profile"
  echo LIVE_PREPARED;;
 arm)
  lock
  if [ "$mode" = live ]; then local_console; offline; no_staged; hook_ok || die 'Verified enabled recovery hook required'; fi
  if ! { [ "$state" = prepared ] && matches baseline; }; then die 'Not prepared'; fi
  atom state armed; echo ARMED;;
 timer)
  lock
  case "$mode:$profile:$arg" in live:mgmt:300|live:direct:600|fixture:mgmt:10|fixture:direct:10) ;; *) die 'Invalid deadline';; esac
  case "$state" in
   committed|rolledback) echo TIMER_CLOSED; exit 0;;
   armed|applying|applied|restoring|reboot-pending) ;;
   *) die 'Not armed';;
  esac
  if absent "$d/ready"; then
   [ "$state" = armed ] || die 'Missing original timer deadline'
   atom ready "$(( $(monotonic) + arg ))"
  else
   regular "$d/ready" || die 'Unsafe deadline marker'
   echo TIMER_RESUMED
  fi
  expiry=$(cat "$d/ready")
  case "$expiry" in ''|*[!0-9]*) die 'Invalid original deadline';; esac
  remaining=$((expiry - $(monotonic)))
  unlock
  if [ "$remaining" -gt 0 ]; then sleep "$remaining"; fi
  lock; runtime_rollback;;
 apply)
  lock
  if [ "$mode" = live ]; then
   local_console; offline; no_staged; hook_ok || die 'Missing recovery hook'; timer_running || die 'No running procd timer'
  fi
  if ! { [ "$state" = armed ] && deadline_ok && matches baseline; }; then die 'No armed ready timer or baseline'; fi
  atom state applying; publish candidate
  if [ "$mode" = live ]; then
   if ! restart_services; then die 'Service activation failed; independent rollback pending'; fi
  fi
  atom state applied; echo APPLIED;;
 commit)
  lock
  [ "$profile" = mgmt ] || die 'DIRECT trial cannot be committed'
  if [ "$mode" = live ]; then
   [ "$arg" = CONFIRM_ISOLATED_MANAGEMENT ] || die 'Explicit isolated management confirmation required'
   fresh_management; no_staged; hook_ok || die 'Missing recovery hook'; timer_running || die 'No running procd timer'
  fi
  if ! { [ "$state" = applied ] && deadline_ok && matches candidate; }; then die 'Not applied or deadline expired'; fi
  atom state committed; echo COMMITTED;;
 rollback)
  lock
  if [ "$mode" = live ]; then
   if [ -n "${SSH_CONNECTION:-}" ]; then fresh_management; else local_console; fi
   hook_ok || die 'Missing boot recovery hook'
  fi
  explicit=yes; runtime_rollback;;
 recover-boot) lock; boot_recover;;
 status)
  lock; printf 'STATE=%s\n' "$state"
  if matches baseline; then echo FILES=BASELINE
  elif matches candidate; then echo FILES=CANDIDATE
  else known_target; echo FILES=PARTIAL; fi;;
 activate|activate-direct)
  case "$action:$arg" in
   activate:ISOLATED_CONSOLE_TRIAL) prep=prepare-live; duration=300;;
   activate-direct:ISOLATED_DIRECT_TRIAL) prep=prepare-live-direct; duration=600;;
   *) die 'Separate isolated console authorization required';;
  esac
  live_preflight
  if ! { absent "$hook" && absent "$link" && absent "$d"; }; then die 'Existing hook or journal; inspect before activation'; fi
  listing=$(ubus call service list "{\"name\":\"$service\"}") || die 'Cannot inspect service registry'
  if printf '%s\n' "$listing" | grep -q "\"$service\""; then die 'Timer already exists'; fi
  sh "$0" "$prep" "$d"
  cp "$d/live-topology-init" "$hook"; chmod 755 "$hook"
  "$hook" enable; hook_ok || die 'Boot hook registration failed'; sync
  sh "$d/guard.sh" arm "$d"
  if ! ubus call service set "{\"name\":\"$service\",\"instances\":{\"timer\":{\"command\":[\"/bin/sh\",\"$d/guard.sh\",\"timer\",\"$d\",\"$duration\"],\"respawn\":[\"3600\",\"2\",\"5\"]}}}"; then
   sh "$d/guard.sh" rollback "$d"; die 'Cannot register timer'
  fi
  i=0
  until [ -f "$d/ready" ]; do
   i=$((i+1)); [ "$i" -le 8 ] || { sh "$d/guard.sh" rollback "$d"; die 'Timer not ready'; }; sleep 1
  done
  timer_running || { sh "$d/guard.sh" rollback "$d"; die 'Timer not running'; }
  if ! sh "$d/guard.sh" apply "$d"; then sh "$d/guard.sh" rollback "$d"; die 'Candidate failed'; fi
  if [ "$action" = activate-direct ]; then
   echo 'ISOLATED_DIRECT_ACTIVE: connect only isolated test endpoints, never home network'
  else
   echo 'ISOLATED_CANDIDATE_ACTIVE: connect only the test laptop to eth0'
  fi;;
 close)
  [ "$mode" = live ] || die 'Live close only'
  local_console; lock
  # A committed trial remains protected until a separate explicit rollback.
  if ! { [ "$state" = rolledback ] && matches baseline; }; then die 'Close only verified restored baseline'; fi
  if ! absent "$hook" || ! absent "$link"; then
   hook_ok || die 'Unrecognised boot hook'
  fi
  ubus call service delete "{\"name\":\"$service\"}" >/dev/null 2>&1 || true
  if ! absent "$hook"; then "$hook" disable; absent "$link" || die 'Boot hook link remained'; rm "$hook"; fi
  sync
  archive="/root/nikas-live-topology-closed-$(date +%Y%m%d%H%M%S)"
  absent "$archive" || die 'Archive collision'
  mv "$d" "$archive"; sync
  echo CLOSED_RESTORED;;
 *) die 'Unknown action';;
esac
