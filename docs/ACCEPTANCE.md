# Acceptance record — 1.0.0-beta013

Record archive SHA-256, exact versions, UTC start/end, operator, physical MAC roles, expected/actual result and pass/fail/untested for every check. Keep endpoint values and credentials out of shared evidence. Repository checks do not prove FriendlyWrt kernel/service behavior.

## Beta006/Beta007 route safety gate

- Record the beta005 isolated TUN /32 success separately from the rejected auto_redirect trial. SSH was restored by reboot; the persistent fw4 include and four residual rules were later confirmed, backed up and removed; a clean reboot confirmed no test rules. Exact lockout cause unproven.
- Beta006: validate generated TUN without auto_route/auto_redirect and rejection of live installation. Run `scripts/bench-routes.sh`; its local HTTP flow, independent namespace watchdog, source-scoped route, management reachability, hard-child-failure DIRECT fallback and host resource comparison must pass. Test actual FriendlyWrt separately from Linux CI. This is not inline policy acceptance.
- On 26 December 2026, the NanoPi FriendlyWrt 24.10.2 isolated beta006 lab returned HTTP 403 before TUN initialization. Changing only the synthetic index.html from 0600 to 0644 resolved the error. All five markers were observed with that temporary lab patch: BEFORE_DIRECT_OK, DURING_TUN_OK, CHILD_FAILURE_DIRECT_OK, AFTER_DIRECT_OK, HOST_UNCHANGED. This confirms the scoped IPv4 lab, not actual VPN egress or live topology. Beta007 packages that fix with a regression test; its unmodified package must be rerun on device.
- On 26 December 2026 the stock beta007 archive verified and all five markers passed on the actual device. A separate parent SIGKILL test returned INDEPENDENT_WATCHDOG_OK; host default route and nft table names remained intact. A transient procd service restored a synthetic file after its launcher was killed (PROCD_ROLLBACK_OK). A configuration archive was copied off-board and SHA-256 matched; this was not a full firmware image or a restore test.
- Beta008 adds persistent synthetic rollback journals and an optional, non-installed boot-recovery hook. Test prepare, arm, timer readiness, apply, expiry, explicit commit, repeated recovery, corrupted baseline refusal, and recovery of pending state with a fresh process. Actual procd and reboot tests are separate from CI; no live root routing or physical port changes are permitted.
- On 26 December 2026 on the actual NanoPi, beta008 verified its archive and version, then returned STATE=rolledback/PAYLOAD=BASELINE after timer expiry and STATE=committed/PAYLOAD=CANDIDATE after explicit commit and expiry. A separately armed and applied test journal with its timer stopped recovered to BASELINE after one authorized reboot; SSH returned, default route and the two normal nftables table names were present, and BOOT_HOOK_REMOVED confirmed temporary hook removal. These are synthetic payload tests only.
- Real physical interface assignment, independent management/recovery access, timed rollback of live topology, IPv6 and inline tests are still required. Do not apply a live topology in beta009.

## Bench gate

- FriendlyWrt backup/package inventory retained; restore performed on the same NanoPi.
- All three ports identified by link/MAC test; transit subnet has no overlap.
- Keenetic reservation/return route and original UXG-Max WAN profile retained.
- DIRECT, Germany and Netherlands each establish new HTTPS sessions with expected egress. The Dec 26 beta002 stand confirmed separate manual loopback SOCKS5 tests with fresh IPv4/Firefox profiles and cleanup. The Dec 26 beta003 stand imported 17 of 21 profiles and established both hostname/Firefox SOCKS5 connections after removing the invalid direct DNS detour. The Dec 26 beta004 isolated tests then verified 30/38 profiles, four real VPN connections, manual selection, DIRECT/PROXY/BLOCK and automatic DE→NL→DIRECT→DE recovery with simulated unavailable outbounds and test-worker restarts. Full TUN/inline/failover under real WAN loss remain untested. Beta005 moves private DNS to 15353 after observing a real UDP 5353 collision; verify TCP/UDP availability and health before installation.
- Russian/non-Russian samples show expected split DNS and egress; DNS success alone is not routing evidence.
- Management has no default route/forwarding; administrator SSH keys and API restrictions work.
- Stopping/restarting gatewayd retains the confirmed Selector until new probes qualify a change.
- Stop and SIGKILL sing-box: interception disappears; new DIRECT sessions and Keenetic-side DNS work. Kill/restart the wrapper separately.
- Invalid config, malformed rules, truncated download and interrupted publication retain known-good data.
- Physical bypass has actually succeeded with the original UXG-Max WAN profile.

Every bench entry must pass before inline installation.

## Inline DIRECT gate

- No transit masquerade/SNAT rules; new internet/DNS sessions work with policy disabled.
- Disconnect TverLine: Keenetic LTE preserves new sessions; restore TverLine and verify return.
- Management isolation, SSH, HA API source restriction and loopback-only Clash API verified.
- DNS fallback remains available when sing-box stops.
- Current backup and exact rollback command verified.

Retain accepted DIRECT evidence at /etc/nikas-vless/state/direct-accepted.json before policy installation. This is an operator acceptance record, not a flag to create before performing checks.

## Policy gate

- Cold startup remains DIRECT until two successful cycles qualify VLESS.
- Russian samples use provider egress; non-Russian use Germany. Verify each explicit proxy suffix (root and subdomain, excluding lookalikes), ads rejection, all local ranges, override conflicts, DNS bootstrap/fallback, resolve before IP-only match, and actual egress per case.
- Import saved provider profiles offline; verify legacy IP/Chrome and DNS-hostname/Firefox profiles, direct IPv4 bootstrap before tunnel establishment, DNS failure and address change; verify redacted fixed rejection reasons and a second and third subscription format; unsupported transports/full provider routing must never silently become active. Confirm selected primary/reserve endpoints and actual location; prove staged data does not alter live files.
- Test an upgrade from beta001 (old current generation without ads) and rule refresh with the pinned ads snapshot intact.
- Distinguish mobile session loss from restricted mobile internet. Confirm permitted direct resources stay usable when available, and report general Internet/VPN reachability separately. Do not treat restricted access as hardware failure or assume a tunnel can restore it.
- Three failed cycles on both Germany probe targets select healthy Netherlands.
- Both paths failing select DIRECT/degraded_fail_open; new sessions and DNS continue.
- Eight consecutive successful cycles restore priority: Germany first, otherwise recovered Netherlands.
- One failed target alone does not fail the route; flapping/stale cycles do not bypass hold-down.
- Local preference changes acknowledge the actual Selector; no black-hole mode exists.
- IPv6 transit is rejected; invalid config/rule refresh rolls back.

## 24-hour soak and HA

Observe at least 24 hours with regular new-session/DNS tests, route history, temperature, storage, restarts and provider changes. Any unexplained loss restarts the soak after correction.

Connect ha-vless-gateway using the separate API token. Verify six GET endpoints, role mapping, stale/unavailable handling, full integration/UI versions and disabled write controls. Confirm no token in browser assets/storage, entity attributes, logs or diagnostic exports.

Release requires actual device evidence, green CI, independent review and owner approval. No release tag before bench acceptance.

### Beta009 transaction lab

Additional required markers from `sh scripts/bench-routes.sh --transaction`:
`TXN_FOREIGN_REFUSED`, `TXN_UNARMED_REFUSED`, `TXN_TIMER_ROLLBACK_OK`, `TXN_COMMIT_OK`,
`TXN_PARTIAL_ROLLBACK_OK`, all original routing markers and
`HOST_UNCHANGED`. Confirm actual lookup and new HTTP request, management
ping and complete lab route/rule restoration while TUN is still alive.
These marks do not authorize any physical or host route change.


### Beta010 shadow configuration transaction

On 26 December 2026, the verified stock beta009 package on the NanoPi
returned all ten transaction and route markers, including HOST_UNCHANGED.
The off-board sysupgrade archive contained network, firewall, dhcp and
dropbear configuration; 1082 installed-package entries were saved. This is
not a full restore test. Both 2.5 GbE ports negotiated 1 GbE with the laptop
adapter; SSH and LuCI were accessible on the existing LAN bridge. All three
ports have distinct permanent addresses; the two bridged ports share an
effective MAC. Do not copy device-specific identifiers into repository inputs.

Beta010 recognizes the exact observed FriendlyElec NanoPi R5S LTS board and
OpenWrt distribution fingerprint, and requires permanent MAC identity for
that fingerprint. It does NOT waive existing live route/overlap gates:
eth0 still has the WAN default route, so live production preflight must
refuse the present layout.

Required shadow test: DEVICE_UCI_PARSED, PREPARED, ARMED, APPLIED, then
STATE=rolledback, FILES=BASELINE, SOURCE_UNCHANGED after expiry. Repeat
with explicit commit and verify FILES=CANDIDATE remains after expiry and
SOURCE_UNCHANGED. CI uses the exact OpenWrt 24.10.2 UCI source pin against
private fixtures (TOPOLOGY_REAL_UCI_OK), plus preservation of a deliberately planted staged edit in a private default-delta path (UCI_STAGED_EDIT_UNCHANGED), partial publication recovery,
foreign-write/corruption/symlink refusal (TOPOLOGY_JOURNAL_OK). On-device
procd/actual UCI source testing is distinct. No real network reload,
physical reassignment, live rollback or release acceptance follows from
these markers.

For a future, separately approved isolated physical trial, require fresh SSH
and authenticated LuCI through Mac directly on eth0 with both transit
cables absent. Verify management remains unavailable on both isolated data
sides over IPv4 and any enabled IPv6, and that no unintended DHCP, DHCPv6
or IPv6 router advertisements escape. A reused session, Wi-Fi route or old
bridge login is not evidence. Verify physical console/bypass separately;
Ethernet management is not a hardware console.

### Beta011 persistent system-config recovery rehearsal

On 26 December 2026 stock beta010 on the actual device returned
DEVICE_UCI_PARSED, PREPARED, ARMED, APPLIED and STATE=rolledback,
FILES=BASELINE, SOURCE_UNCHANGED after expiry; explicit commit likewise
returned STATE=committed, FILES=CANDIDATE, SOURCE_UNCHANGED. This qualifies
the shadow transaction only.

Beta011 rehearses the disk recovery primitive against a separate persistent
system/etc/config tree inside a private journal. File bytes and owner,
group and mode are checked, and each replacement is synced before/after
same-filesystem rename. No live target can be passed; actual /etc/config
is read-only. HOST_RECOVERY_JOURNAL_OK covers partial application, fresh
recovery, timeout, commit preservation, corrupt/foreign metadata and
symlink/hardlink refusal. The optional boot hook requires a selected
journal's explicit BOOT_REHEARSAL marker and records the actual boot ID.
Device acceptance requires source-unchanged, baseline after expiry,
candidate after commit, and (separately approved) recovery after a real
reboot from applied or partially applied state while the original timer
cannot run. The real live network reload and independent console remain
unqualified; no production installation or topology change is authorized.

### Beta012 actual isolated topology transaction

Physical beta011 on 26 December 2026 passed timer expiry, explicit commit
and an interrupted persistent copied-config transaction across a real
reboot (BOOT_CHANGED, BOOT_RECOVERY_OK, SOURCE_UNCHANGED). The temporary
boot hook was removed; fresh SSH, original default route and the two
expected nft tables were confirmed. That evidence covers the five-file
disk primitive, not service reactivation or live topology.

Beta012 introduces a separate, explicitly authorized offline commissioning
entry point. CI exercises its exact transaction engine in private fixtures:
LIVE_TOPOLOGY_TRANSACTION_OK, LIVE_TOPOLOGY_BOOT_ENTRY_OK,
LIVE_TOPOLOGY_REAL_UCI_OK and UCI_STAGED_EDIT_UNCHANGED. This includes worker restart without extending the original deadline,
late commit refusal, partial recovery, timer/commit, reboot-pending,
fresh boot restoration, committed rollback, guard corruption, foreign
metadata and symlink refusal. CI does not simulate physical console or
actual FriendlyWrt service restarts as a successful device trial.

Physical acceptance (first trial **do not commit**):
1. Verify interactive root login on physical serial or HDMI console,
   independent of SSH/LuCI. Retain the already verified off-board backup.
2. Physically unplug all Ethernet cables; preflight must refuse any
   link or mismatch. Check exact board/OS and PCI/native device identities.
3. After separate owner authorization, activation must install and verify
   the early boot hook and running independent procd timer before changing
   any of the five files. Bounded actual service restart and validated
   runtime IPv4 management, firewall and absence of defaults required.
4. Connect only laptop directly to eth0 using the isolated TEST-NET
   address. Fresh authenticated SSH and LuCI required. No forwarding,
   DHCP server or management on the data ports. Do not edit UCI.
5. Permit timer expiry; it must restore exact bytes and metadata, record
   reboot-pending, reboot, then record rolledback and current boot ID.
   Reconnect original LAN cable and verify original SSH, LuCI, WAN route
   and nft tables after restoring original cabling. Close the verified
   journal from console, removing only the exact owned boot hook.
6. Only a separate repeat can explicitly commit through fresh isolated
   management SSH. Remaining IPv6 and negative data-side tests plus
   actual policy/inline acceptance are separate gates.

Production installer and policy activation remain blocked. No home
network changes or cutover are authorized by beta012 itself.

### Beta013 scoped isolated physical DIRECT transit

On 26 December 2026 stock beta012 was tested on the actual device.
Interactive HDMI/USB keyboard root console, physical disconnection,
LIVE_PREFLIGHT_OK, APPLIED and ISOLATED_CANDIDATE_ACTIVE were observed.
Fresh authenticated SSH and the LuCI login page worked over a direct
laptop cable to eth0. No commit was attempted. Timer expiry independently
restored the real five files and rebooted. STATE=rolledback,
FILES=BASELINE, BOOT_CHANGED and BOOT_RECOVERY_OK were confirmed;
original SSH, authenticated original LuCI, default route and two expected
nft tables returned after recabling. CLOSED_RESTORED and removal of the
laptop temporary address confirmed cleanup. This qualifies management
and actual rollback, not transit or VPN.

Beta013 extends the same guard with a separately identified DIRECT
profile, static test subnets on eth1/eth2, scoped IPv4 forwarding only,
no NAT, default gateway, DHCP/RA/DNS or live commit. Management-only
candidate bytes remain unchanged; DIRECT profile identity is checksummed
in the journal and its ten-minute timer is independently supervised.
DIRECT_TRANSIT_PROFILE_OK, DIRECT_TRANSIT_REAL_UCI_OK and
UCI_STAGED_EDIT_UNCHANGED cover rollback, commit refusal, profile
corruption, candidate semantics, auth and metadata preservation.
DIRECT_NO_NAT_OK, DIRECT_SCOPE_OK, DIRECT_MANAGEMENT_ISOLATED,
DIRECT_IPV6_MODEL_BLOCKED and DIRECT_KERNEL_MODEL_HOST_UNCHANGED exercise
an isolated real kernel nft model derived from the parsed UCI; this is
not the actual FriendlyWrt fw4 ruleset or physical forwarding.

Physical acceptance (separate approval required):
- All cables initially unplugged, independent physical console,
  exact board/preflight, original backup, validated startup and armed
  rollback before applying the constrained DIRECT profile.
- Two physically independent test endpoints on eth1 and eth2, static
  bench addresses/routes, no default or external link. Probe fresh
  HTTP/8080 and ICMP from downstream; upstream server logs the original
  downstream address (not the gateway). Confirm TCP/8081 is listening
  upstream but denied from downstream, reverse new sessions denied,
  management inaccessible via either data port, IPv6 forwarding denied.
- Verify independent eth0 SSH and LuCI, temporarily using an independent
  admin endpoint or by moving a test laptop after transit has been
  verified. The trifold concurrent test requires a third independent
  Ethernet NIC/endpoint; do not infer it from sequential tests.
- No commit: allow expiry, disconnect both isolated data cables before
  reconnecting original topology, verify byte/metadata baseline, new
  boot ID, original management, route and firewall, close the journal.
- Production addresses, upstream return route, actual inline DIRECT,
  VLESS policy, failover and soak remain separate future gates.
