# NanoPi R5S deployment

Supported: NanoPi R5S LTS 4+64 GB, FriendlyWrt 24.10.2, sing-box 1.12.22 with Clash API. Build 1.0.0-beta014 is a bench candidate, not an OS image. Keep local console access and the labeled physical bypass cable available.

## Preparation and MAC inventory

Record the archive SHA-256, binary versions, FriendlyWrt backup, package inventory and current Keenetic/UXG-Max settings. Keep production inputs in a root-owned 0700 preparation directory; secrets are 0600. Never paste credential values into chat, issues or CLI value arguments.

Label both ends of the 2.5 GbE cables UPSTREAM/Keenetic and DOWNSTREAM/UXG-Max WAN. Label the 1 GbE cable MANAGEMENT/UniFi VLAN. Identify each port by link test and MAC; example interface names/MACs are not physical assignments.

Choose a transit subnet distinct from Keenetic, UniFi/VLAN, VPN and management networks. Initial proposal: 192.168.2.0/24, NanoPi .1, UXG-Max WAN .2 with gateway/DNS .1. Reserve NanoPi's upstream DHCP address on Keenetic and add a static return route for transit through it. Management has no default gateway or forwarding path.

Verify administrator SSH key login before applying topology. The generated network/firewall/dhcp files replace this dedicated appliance's topology; inspect every file and retain the current backup.

## Prepare and inspect

For initial installation using saved provider profiles, first stage compatible credentials by following [policy and local import](POLICY_V1_1.md). Existing managed installations preserve their active credentials. Do not copy imported JSON over the runtime.

Verify the archive checksum against its trusted build record and companion file, then extract into a new private directory. In that directory:

```sh
bin/gatewayctl --version
sing-box version
bin/gatewayctl --config-root /root/nikas-prepared preflight
```

Expected: 1.0.0-beta008, sing-box 1.12.22 with with_clash_api, and preflight validated. Hardware, overlap or reserved-resource errors stop deployment. The private sing-box DNS listener is now 127.0.0.1:15353 (TCP and UDP), forwarded first by dnsmasq and checked by gatewayd; multicast DNS on 5353 remains untouched. Live preflight briefly probes both bind protocols and refuses an occupied port, including managed upgrades; review and stop only the owned gateway service during a separately authorized maintenance window if needed, never an unrelated service. An inventory-file simulation is not live socket evidence. No live configuration changed; rollback here is to leave the current system in service.

Prepare local files:

```sh
sh scripts/install.sh --config-dir /root/nikas-prepared --secrets-file /root/nikas-prepared/secrets.json --stage direct
```

Expected: a timestamped backup and exact restore command, validated config, and /etc/nikas-vless/network-plan/. Save the printed rollback command locally and inspect the plan. Existing secrets are preserved; independent API/Clash tokens are generated locally.

## Beta008 isolated route acceptance only

The beta005 on-device auto_route/auto_redirect trial lost SSH. Source review of sing-tun v0.7.11 and physical inspection confirmed a persistent OpenWrt include (`/etc/nftables.d/0-sing-box-auto-redirect.nft`) plus four fw4 rules survived reboot. This proves an incomplete cleanup; the exact cause of the lockout was not captured. The file was moved to a local recovery backup and a clean reboot verified no test rules. Do not repeat host auto_redirect, clone fw4 into a network namespace (the filesystem is still shared), or reload fw4 from an unprotected SSH trial.

Beta008 generates a TUN without auto_route or auto_redirect. It blocks live `--apply-network` and policy installation until an explicit production route backend and management rollback have been accepted. Do not upgrade a working gateway with this bench build. The prior installation runbooks are not authorization to apply policy. For this stage, extract the candidate into a new private `/tmp` directory, verify its hash and version, and run only:

```sh
sh scripts/bench-routes.sh
```

This test creates only private network namespaces (client/router/upstream), using synthetic IPv4 addresses and local HTTP, without provider data or a physical interface. An independent 60-second deadline removes the namespaces even if the orchestrator dies. It applies a single destination-scoped IPv4 rule to the virtual data ingress, verifies a real TUN route and management traffic, kills sing-box and verifies new DIRECT sessions, and compares host routes/rules/nft table names. Expected: BEFORE_DIRECT_OK, DURING_TUN_OK, CHILD_FAILURE_DIRECT_OK, AFTER_DIRECT_OK, HOST_UNCHANGED. CI also kills the orchestrator to check the independent watchdog. No inline production behavior is accepted by these checks.

Do not proceed to inline DIRECT or policy until the management access design, separate timed rollback, and physical bypass have been independently verified and specifically approved. Preserve the existing working Keenetic configuration and PR state.

## Next gate: offline physical management and rollback qualification

No production configuration or cables need to change for preparation. The
current bench uses the LAN bridge for SSH; it is not the final management
port. Record MAC/link mapping for all three ports and check the proposed
management and transit subnets against the existing LAN, WAN, VPN and VLAN
routes. Reserve addresses only in the commissioning plan until approved.

Before any host routing trial:

1. Prove an independent management path (local serial console or a physically
   separate management port and laptop), including recovery without the data
   path. Keep the existing SSH session and a physical bypass procedure.
2. Keep the working Keenetic and downstream router configuration unchanged.
   Store a persistent, validated backup and local recovery instructions; the
   prior /tmp evidence disappeared on reboot. Validate the recovery path on
   the isolated bench before trusting it on the live appliance.
3. Design an explicit owned route table/rule backend, not sing-box OpenWrt
   auto_redirect. It must leave the management and local-subnet paths alone,
   add scoped IPv4 rules last, remove only owned objects, and provide timed
   rollback independent of the controlling shell. Test both SIGKILL and loss
   of connectivity; a namespace watchdog is not proof of host rollback.
4. Only after separate approval, test isolated physical data links with
   independent management and rollback armed, then consider inline DIRECT.
   Verify DNS, tunnel failure, new sessions, IPv6 handling and recovery;
   never count the synthetic HTTP result as real VLESS egress.

## Beta008 persistent recovery bench (synthetic only)

The normal gateway installer still rejects live `--apply-network` and policy
activation. The new guard is independent of that installer; it writes only a
private, single-use test journal under /root (or /tmp for unit tests). It
never writes system configuration, physical interfaces, routing, firewall
rules or provider secrets. The existing namespace routing lab is unchanged.

With the verified extracted package, run on the separate FriendlyWrt device:

```sh
d=/root/nikas-rollback-bench-$(date +%Y%m%d%H%M%S)
sh scripts/bench-rollback-guard.sh start "$d"
sleep 25
sh "$d/guard.sh" status "$d"
sh "$d/guard.sh" clean-service "$d"
```

Expected: PREPARED, ARMED, APPLIED, then STATE=rolledback and
PAYLOAD=BASELINE. The procd worker lives independently of the SSH launcher.
The journal and copied executable survive reboot. Explicit commit is a
separate test: create a new unique journal, run start, verify APPLIED, then
run `sh "$d/guard.sh" commit "$d"` before expiry; after the deadline
STATE=committed and PAYLOAD=CANDIDATE must remain. Closed journal directories
are retained as evidence; never reuse an identifier.

The optional `scripts/bench-rollback-init` is a *bench-only* startup example,
not part of the active OpenWrt overlay and not enabled by package extraction
or installer. A fresh process can recover a pending journal immediately;
automatic execution during a real reboot requires separate owner approval
to install/enable the isolated startup hook, then a controlled reboot and
evidence. Do not treat simulated boot recovery as a real reboot result.
No actual network rollback is implemented or claimed by this candidate.

### Management design for later physical commissioning

Use the single native 1 GbE interface for management only and the two
2.5 GbE interfaces as upstream/downstream. Assign management a collision-free
static subnet, no default route and no forwarding. Keep SSH and LuCI reachable
only from the authorized management network; preserve the current LAN SSH
until the separate path is independently verified. An Ethernet management
path is not hardware out-of-band: it still depends on the kernel and firewall.
A real host rollback must be demonstrated first, including restoration after
reboot and failure of connectivity. Keep a serial/physical bypass fallback
available. No port migration or firewall change is authorized by this package.


## Beta010 isolated management preparation

The current observed layout is eth0 WAN/WAN6 and the two 2.5 GbE ports in
br-lan. On this model, use each port's permanent address from ethtool -P;
effective bridge addresses can be equal. Production preflight still
rejects a default route on the intended management port. No bypass of this
gate or physical reassignment is included.

The new bench topology guard snapshots the real network, firewall, DHCP,
dropbear and uhttpd UCI files into a private root-owned journal. It builds
an isolated, offline commissioning candidate: eth0 at 192.0.2.1/30 with
a directly wired laptop at 192.0.2.2, eth1/eth2 disabled for the trial,
no default gateway, DHCP, NAT or forwarding; SSH/LuCI restricted to
the laptop and HTTP(S) listeners bound to management only. These are
test-net addresses for an isolated cable, not a production subnet.
Existing SSH authentication and LuCI TLS/redirect settings are retained.
The actual UCI parser uses unique alternate package names and private
configuration/delta paths. Pending real UCI edits and nonstandard SSH or
LuCI instances/listener ports cause refusal. Candidate UCI syntax is
validated, not the live firewall rule generation or service operation.

After checksum/version verification run from the extracted archive:

```sh
d=/root/nikas-topology-bench-$(date +%Y%m%d%H%M%S)
sh scripts/bench-topology-guard.sh start "$d" &&
sleep 50 &&
sh "$d/guard.sh" status "$d" &&
sh "$d/guard.sh" host-unchanged "$d" /etc/config &&
sh "$d/guard.sh" clean-service "$d"
```

All file replacements occur **only** in the journal's current/ shadow
directory; the live configuration is read only and compared byte-for-byte.
A procd timer rolls back that shadow independently of the SSH shell.
This is not a real host network rollback or a change to the management
address. Use another unique journal for an explicit commit trial. Only
after physical acceptance and separate approval may a later revision
test a protected actual isolated port reassignment. Keep all existing
cables until then, and retain console/bypass as the separate fallback.

## Beta011 persistent system-config recovery rehearsal

Do not run the live installer or alter cable assignments. In the verified
extracted archive, use:

```sh
d=/root/nikas-host-recovery-bench-$(date +%Y%m%d%H%M%S)
sh scripts/bench-host-recovery.sh start "$d" &&
sleep 50 &&
sh "$d/guard.sh" status "$d" &&
sh "$d/guard.sh" source-unchanged "$d" /etc/config &&
sh "$d/guard.sh" clean-service "$d"
```

Expected HOST_RECOVERY_PREPARED, ARMED, APPLIED, STATE=rolledback,
FILES=BASELINE, SOURCE_UNCHANGED. Repeat with a fresh journal and explicit
commit before expiry; verify STATE=committed, FILES=CANDIDATE,
SOURCE_UNCHANGED. Source metadata is verified in addition to bytes.
The journal target is a separate private system/etc/config tree. The
optional boot hook is not installed or enabled by extraction or installer.
Test actual boot recovery only with separate owner approval; preserve
the verified off-board backup and normal network state. A later live
isolated commissioning trial still needs a verified physical console.

## Beta012 live isolated commissioning (separate authorization required)

Do not run the general installer. This is the first package containing
an actual system configuration transaction, disabled until an explicit
physical-console invocation. It is not a production or inline policy
install. Disconnect all three Ethernet cables physically, verify an
interactive root login directly on the NanoPi, and retain the off-board
backup. Web or SSH access is not a physical recovery console.

The read-only preflight, invoked from the actual local console:

```sh
sh scripts/live-topology-guard.sh preflight /root/nikas-live-topology
```

It checks the observed board/release, permanent port identities, no
physical link, existing UCI topology, absence of staged changes, available
tools/services and boot order. It refuses to modify anything. Run the
actual activation only after the owner separately approves the offline
trial and preflight is successful:

```sh
sh scripts/live-topology-guard.sh activate /root/nikas-live-topology ISOLATED_CONSOLE_TRIAL
```

The unique journal persists the baseline and candidate, installs a
verified early boot handler and independently armed 300-second procd
timer before changing the five files. The procd respawn settings are verified; a restarted worker retains the original monotonic deadline. It restarts only the six named
network/management services with bounded timeouts. If interrupted or a
check fails, the guard restores known files and requests a controlled reboot;
the next boot recovers pending state before network services start.
If state or target contents are foreign/corrupt, it refuses rather than
overwriting unrelated edits; finish recovery at the physical console.

After APPLIED and ISOLATED_CANDIDATE_ACTIVE, plug only the isolated
laptop into eth0; configure the laptop 192.0.2.2/30, with **no gateway,
DNS or other routed connection on that interface**. Verify fresh SSH
and authenticated LuCI at 192.0.2.1, then permit expiry. Do not import
profiles, connect home cables, edit UCI or commit during this first run.
After automatic restoration and reboot, reconnect the original cables
and verify the original management and route before closing the journal
from the physical console using the copied guard's close action. Retain
closed evidence off-board as appropriate. Actual physical results must
be recorded before any later live commit or inline routing.

## Beta013 isolated two-port DIRECT trial

This profile is NOT production cutover. It does not configure a default
gateway, NAT, provider secrets, TUN or DHCP/RA/DNS service. Use two
independent wired test endpoints, preferably separate computers. Two
addresses on one operating system are not proof of real physical transit.
Use one device as an upstream synthetic HTTP server and one as a client.
Maintain the already tested HDMI/USB physical local console and the
verified off-board backup. A third independent NIC/endpoint permits
simultaneous Ethernet management; otherwise verify management
separately by temporarily moving one endpoint to the management port.

| Interface | NanoPi address | Isolated test peer |
|---|---|---|
| eth0 management | 192.0.2.1/30 | 192.0.2.2/30 |
| eth1 upstream | 198.18.254.1/30 | 198.18.254.2/30 |
| eth2 downstream | 198.18.254.5/30 | 198.18.254.6/30 |

On each peer use only a temporary static address and a host route,
not a default gateway. Upstream: route 198.18.254.6/32 via 198.18.254.1.
Downstream: route 198.18.254.2/32 via 198.18.254.5. No address or route
is to be applied on a working network. Disconnect test endpoints from
other routed networks if practical, and never enable forwarding on
them. The admin peer needs no additional route.

From the actual local physical console with all Ethernet cables unplugged,
verify the same read-only preflight as beta012:

```sh
sh scripts/live-topology-guard.sh preflight /root/nikas-live-topology
```

Only after separate owner authorization for the physical DIRECT trial:

```sh
sh scripts/live-topology-guard.sh activate-direct /root/nikas-live-topology ISOLATED_DIRECT_TRIAL
```

Wait for APPLIED and ISOLATED_DIRECT_ACTIVE. Only then connect isolated
test endpoints, NEVER the home uplink. The timer gives up to 600 seconds
from arming, not from cable connection. On the upstream device, with
the bench address active, run the packaged Python 3 synthetic server:

```sh
python3 direct-test-server.py
```

It listens only on 198.18.254.2 ports 8080 and 8081, serves constant text
and does not read local files. It prints the actual client source address.
On the downstream test peer, ping 198.18.254.2 and request
http://198.18.254.2:8080/ (expect NIKAS_DIRECT_OK; server source must be
198.18.254.6). Port 8081 must fail across the router even though
the upstream server is listening. A new reverse ICMP request must also
fail. For data-side management denial, temporarily add a host route to
192.0.2.1 via the respective peer gateway and verify no SSH, HTTP or
HTTPS connection. Remove temporary routes/addresses afterwards.

No DIRECT profile commit is available. The first run always expires and
restores the original configuration. Do not attach home cables until
STATE=rolledback, FILES=BASELINE and the new boot is verified. Recovery
uses the same physical console and close action as beta012. The
management-only activate action retains its verified 300-second
duration; DIRECT uses 600 seconds.

## Beta014 single-destination physical VLESS test

This is **not** an inline installation, and changes no UCI, firewall, DNS, permanent service or physical port assignment. The real DIRECT path and the local loopback SOCKS VLESS path were individually confirmed on the physical NanoPi; the new test proves whether one forwarded client flow can use the tunnel. Keep the known independent console and physical bypass available; leave the home router and other equipment unchanged. Only the test laptop connects to the dedicated NanoPi LAN and uses its already verified local profile. No actual provider values belong in this repository.

After archive verification, select a current public IPv4 HTTPS test endpoint and check a DIRECT request from the wired laptop using a temporary host-only route (no default route). Run from SSH on that laptop in the extracted package:

```sh
sh scripts/live-single-vless.sh preflight /root/private-profile/config.json 192.168.2.225 PUBLIC_TEST_IPV4
# Only after separate physical trial approval:
sh scripts/live-single-vless.sh start /root/private-profile/config.json 192.168.2.225 PUBLIC_TEST_IPV4
```

The example client address must match SSH_CONNECTION. The source must be a private 0600 one-VLESS SOCKS profile. The renderer copies the sole outbound, and sing-box checks the derived config before any route. A transient independent 120-second procd deadline is armed before the new TUN and before the route. Expect SINGLE_TRIAL_ARMED and SINGLE_TRIAL_ACTIVE_120S_FROM_ARM. Test from Mac with its own VPN/proxy off and an explicit host route via NanoPi; use curl --resolve with the selected IPv4 and normal certificate validation. Compare DIRECT and VLESS egress, verify local SSH while the candidate is active, and verify DIRECT again after deadline. Do not copy private output or real addresses to the repository.

```sh
sh scripts/live-single-vless.sh status
# Optional early termination:
sh scripts/live-single-vless.sh rollback
sh scripts/live-single-vless.sh status
sh scripts/live-single-vless.sh close
```

Expect STATE=rolledback, empty RULE/ROUTE and TUN_ABSENT before close. Close removes the derived profile and stops its timer; no commit is supported. A subsequent start requires a new trial. Refuse foreign routes rather than deleting them. If live forwarding blocks TUN, allow automatic rollback; do not modify firewall during this test. No full traffic, DNS, IPv6 or inline behavior is established by this gate.
