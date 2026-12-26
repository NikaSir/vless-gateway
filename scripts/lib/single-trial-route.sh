#!/bin/sh
# shellcheck disable=SC2154
# Shared route operations. Caller validates the journal/address scope and holds
# the lock. Refuse all foreign objects; never flush tables or change main.
snapshot() {
 rules=$(ip -4 rule show) || die 'Cannot read policy rules'
 rule_found=$(printf '%s\n' "$rules" | awk '$1=="9020:"')
 if [ -n "$rule_found" ]; then
  printf '%s\n' "$rule_found" | awk -v c="$client" -v d="$dest" '
    NR==1 && NF==9 && $1=="9020:" && $2=="from" &&
    ($3==c || $3==c "/32") && $4=="to" &&
    ($5==d || $5==d "/32") && $6=="iif" && $7=="br-lan" &&
    $8=="lookup" && $9=="20220" {good=1}
    END{exit !(NR==1 && good)}' || die 'Foreign rule at trial priority'
 fi
 # Linux reports a nonexistent FIB table with nonzero status. A successful
 # full-table read remains mandatory; the exact table lookup catches aliases.
 ip -4 route show table all >/dev/null || die 'Cannot read routes'
 route_found=$(ip -4 route show table 20220 2>/dev/null || :)
 if [ -n "$route_found" ]; then
  owned=$(ip -4 route show table 20220 exact "$dest/32" dev nikas-tun014 proto 99 scope link)
  [ -n "$owned" ] && [ "$(printf '%s\n' "$route_found" | wc -l)" -eq 1 ] &&
   [ "$(printf '%s\n' "$owned" | wc -l)" -eq 1 ] || die 'Foreign route in trial table'
 fi
}
baseline() { snapshot; [ -z "$rule_found" ] && [ -z "$route_found" ] || die 'Trial resources occupied'; }
candidate() { snapshot; [ -n "$rule_found" ] && [ -n "$route_found" ] || die 'Incomplete trial route'; }
apply_route() {
 baseline
 ip -4 route add "$dest/32" dev nikas-tun014 table 20220 proto 99
 ip -4 rule add priority 9020 from "$client/32" to "$dest/32" iif br-lan lookup 20220
 candidate
}
rollback_route() {
 snapshot
 if [ -n "$rule_found" ]; then ip -4 rule del priority 9020 from "$client/32" to "$dest/32" iif br-lan lookup 20220; fi
 if [ -n "$route_found" ]; then ip -4 route del "$dest/32" dev nikas-tun014 table 20220 proto 99; fi
 baseline
}
