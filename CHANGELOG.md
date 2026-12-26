# Changelog

All notable project changes are recorded here.

## [Unreleased]

## [1.0.0-beta014] — one VLESS, one client, one destination trial

- Derive a private TUN config from the existing local single-VLESS SOCKS profile, with auto_route and auto_redirect disabled. No imported listeners, DNS or experimental state.
- Factory topology only: an explicit single-source and single-destination IPv4 policy route; independent 120-second procd timer and owned-object rollback. No persistent changes or commit; production installer remains blocked.
- Add model and real namespace scope/cleanup checks; real VLESS transit on NanoPi remains a physical acceptance gate.

## [1.0.0-beta013] — isolated scoped DIRECT transit candidate

- Preserve the successful beta012 management-only profile, add isolated static addresses on both data ports and exact IPv4 ICMP/TCP 8080 forwarding from a designated downstream host to a designated upstream host; no NAT/default route/DHCP/RA/DNS service.
- Bind explicit DIRECT profile identity to the protected journal and 600-second independent timer; refuse all direct-profile commits, preserve console/early boot recovery and actual rollback.
- Add packaged constant-response upstream test server, exact UCI contract assertions and isolated real kernel nft model tests for positive forwarding, original source, scope, management isolation and IPv6 denial. Actual physical forwarding and production inline policy remain separate gates.

## [1.0.0-beta012] — isolated live management trial candidate

- Require exact NanoPi board/firmware and port identity, actual physical console, disconnected cables, original UCI shape and empty staged edits before separate activation.
- Add a fixed live journal, verified early boot recovery and independent procd deadline before publishing the five configuration files. Bounded service restart, validated management firewall, explicit fresh SSH commit, exact file/metadata rollback followed by controlled reboot.
- Exercise the same state machine against private fixture paths, including interrupted apply, expiry, late commit refusal and early boot recovery. The normal installer and all inline policy remain gated; real service and physical acceptance are outstanding.

## [1.0.0-beta011] — persistent system-config recovery rehearsal

- Carry forward the verified beta010 UCI candidate generator and preserve the original source bytes, owner/group and mode across a private system-shaped target. Verify and sync each atomic file replacement and the journal.
- Add an optional early bench boot hook that checks the selected persistent guard checksum and records the actual boot ID after recovery. Keep it outside the installer overlay; actual /etc/config is read-only.
- Test partial publication, expiry, explicit commit, real UCI candidate, preservation of staged edits and source metadata, corrupt journal/executable and symlink/hardlink refusal. Live topology changes and actual service reactivation remain gated.

## [1.0.0-beta008] — persistent rollback bench

- Add a durable, locked, single-use synthetic transaction journal; persist the pending state before changes, apply only with a ready timer, recover idempotently and require an explicit commit. A late timer cannot roll back a committed transaction. Invalid baselines are refused.
- Add transient procd timer startup and an optional bench-only boot recovery example (not installed/enabled). Persist the guard outside /tmp for a separately approved reboot test. Neither script touches live network, firewall, UCI, or physical ports.
- Record physical beta007 and procd probe results; retain production installer gates and independent management acceptance.

## [1.0.0-beta007] — bench compatibility correction

- Make only the synthetic lab HTTP response file mode 0644, keeping its parent directories private. FriendlyWrt uhttpd rejects mode 0600; Python HTTP server did not exercise this check. Add mode/body regression and package the fixture helper.
- The temporary beta006 correction on physical NanoPi produced all five expected markers; beta007 itself still requires a repeat run. Retain all live topology and policy gates.
- Document the next offline commissioning gate; no production routing change.

## [1.0.0-beta006] — isolated bench candidate

- Disable sing-box auto_route and auto_redirect in generated TUN configuration. On FriendlyWrt, sing-tun v0.7.11 writes an OpenWrt fw4 include and reloads the firewall; the rejected beta005 trial lost SSH and left persistent rules after reboot. Exact loss-of-management cause remains unproven.
- Add isolated client/router/upstream routing lab, explicit destination-scoped policy route, real local HTTP and management checks, hard-kill DIRECT fallback, independent timed namespace cleanup and host baseline comparison. Add a CI watchdog test and package the lab script.
- Reject live topology application and policy installation in this candidate. No production inline routing or rollback claim yet; real device acceptance and out-of-band management design are mandatory.

## [1.0.0-beta005] — bench candidate

- Move private DNS listener, dnsmasq forwarding and daemon health probe to loopback port 15353, avoiding the observed FriendlyWrt multicast DNS port 5353 collision. Keep direct DNS fallback and policy unchanged.
- Refuse a busy private DNS port in live preflight (TCP and UDP, including upgrades); no unrelated services are stopped. Add socket, renderer, health and forwarding consistency regressions.
- Beta004 isolated NanoPi tests accepted mixed-source imports, four working VPN connections, policy routing, and automatic selector transitions with simulated failure. Beta005 full TUN and inline deployment still require separate acceptance.

## [1.0.0-beta004] — bench candidate

- Fix sing-box 1.12.22 runtime startup failure of the generated direct UDP DNS server: let its native direct dialer operate without the redundant direct detour. Encrypted DNS still follows the active selector.
- Test real process startup and a local UDP DNS query with the pinned sing-box, not just syntax validation. No TUN, external traffic or provider credentials in this fixture.
- Prior beta003 stand validation established both original hostname/Firefox connections with this correction applied to isolated SOCKS5 test files; beta004 and full TUN/failover still require on-device acceptance.

## [1.0.0-beta003] — bench candidate

- Preserve DNS hostname endpoints and the provider-selected Chrome/Firefox TLS fingerprint for saved TCP/REALITY/Vision URI and Xray imports. Legacy files without a fingerprint retain Chrome. Hostname dial resolution uses the configured direct IPv4 DNS server, not the active VPN selector.
- Return fixed, redacted diagnostic reason codes for rejected profiles; do not activate provider routing, import gRPC, or change live configuration.
- Add regression and pinned sing-box checks. Manual IPv4/Firefox SOCKS5 success on the NanoPi is prior stand evidence only; hostname bootstrap, TUN, failover, and soak still require acceptance.

## [1.0.0-beta002] — bench candidate

- Implement policy 1.1 precedence with nine explicit proxy suffixes, exact `category-ads` snapshot pinned to release, local infrastructure exceptions, DNS classification, and resolve before RU IP matching.
- Preserve existing DE/NL/DIRECT controller, backup, rollback and API contract. Install the ads policy separately from periodically refreshed RU/override generations, including on upgrade.
- Add root-only offline `import-list` inspection and staging for compatible saved VLESS lists (plain/base64) and Xray JSON outbounds. Never import provider routing or overwrite active secrets.
- Add import, precedence, upgrade and artifact regression checks. Physical device, actual provider formats, data parity and 24-hour soak remain unverified.

## [1.0.0-beta001] — bench candidate

### Added

- NanoPi R5S-only gateway, strict DE/NL/DIRECT controller and root local CLI.
- Typed rendering, atomic configuration/rule activation and known-good rollback.
- Authenticated read-only API v1 with freshness/unavailable semantics.
- FriendlyWrt/procd fail-open overlay, DNS fallback, prepared topology and SSH-key gate.
- Validated backups, idempotent installer, deterministic ARM64 archive and acceptance runbooks.

Real-device bench, inline gates and 24-hour soak remain required.

### Added

- Initial GitHub repository bootstrap and gateway scope documentation.
