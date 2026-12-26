# Rollback and physical bypass

## Beta008 bench rollback

The isolated lab uses unique private namespaces and an independent 60-second timer, not the physical firewall or host routing. `HOST_UNCHANGED` confirms host IPv4 route/rule snapshots and nft table names match. If a prior beta005 auto_redirect run left the exact persistent include mentioned in DEPLOYMENT.md, inspect it before any trial, back up that exact generated file, validate fw4 and recover using the local console/reboot. Do not delete arbitrary fw4 includes or flush the firewall. The live topology and policy installer is blocked in beta008; live timed rollback remains a separate acceptance gate.

## Software DIRECT

Verify management/console access and inspect gatewayctl status before stopping interception:

```sh
/etc/init.d/nikas-sing-box stop
```

Expected: reserved nft/rules/routes removed, kernel IPv4 forwarding active, dnsmasq available through Keenetic fallback. Verify a new TCP connection and DNS. Existing proxy sessions may reconnect. If DIRECT fails, check Keenetic's transit return route and use physical bypass. Before restarting, validate configuration; restore if it fails.

## Restore

Use the exact timestamped archive printed by the installer. Verify root ownership, 0600 mode and adjacent SHA-256 record; retain another local copy. Backups contain credentials and must never be uploaded unencrypted.

```sh
gatewayctl restore --backup /etc/nikas-vless/backups/SELECT_VERIFIED_ARCHIVE.tar.gz --yes
```

Expected: checksum/metadata/path validation before archive writes; previous files restored and policy returned to DIRECT. Verify SSH, transit addressing, DNS and new internet sessions. Re-enable policy only after renewed validation/acceptance. If restore cannot finish, bypass and use the console.

Restore uses individually atomic file replacements, not a filesystem-wide transaction. Power loss during restore requires repeating it from the console; keep bypass available until verification.

Backup format 2 records the owned path scope and restores absence as well as contents, including service enablement links. It retains the backup directory and unrelated files. Format-1 development archives are rejected. If service recovery fails after files are restored, the command reports failure; keep bypass available and finish recovery locally.

An interrupted installer leaves `/etc/nikas-vless-install.transaction`. The next invocation restores its referenced backup before a new preflight or installation. Do not delete this marker to bypass recovery. Catchable signals and installation failures attempt that restore immediately. A failed automatic restore retains the marker and prints the failure.

Configuration activation records `config.json.transaction` before publication and retains `config.json.previous` until health acknowledgement. Normal sing-box startup recovers an unfinished publication before validation. `gatewayctl --config-root /etc/nikas-vless recover-config` performs the same disk recovery while stopped; validate afterwards before starting.

## NanoPi power loss

Software cannot bridge an unpowered NanoPi. Identify labeled cables and the original UXG-Max WAN profile before disconnecting anything. Restore that profile's pre-NanoPi addressing/DNS, then connect Keenetic directly to the selected UXG-Max WAN using the bypass cable.

Expected: UXG-Max uses its original Keenetic-side WAN settings, and new internet/DNS sessions work on TverLine and LTE. If bypass fails, verify the original profile, cable labels, selected WAN port and provider status locally. Do not add temporary NanoPi masquerade to hide a missing return route. Reinsert NanoPi only after bench acceptance.

Beta008 adds a *synthetic* persistent journal and timer. Its only payload is
one literal test file. The prepare/arm/apply ordering journals the pending
state before mutation; file lock serializes expiry and explicit commit.
A fresh invocation can restore the pending file without the original script
or SSH session. The optional boot hook is deliberately not installed by
default. A successful synthetic recovery is not proof of network or firmware
recovery; retain the off-board configuration backup, package inventory,
independent management path, and physical bypass before live trials.

## Beta009: real kernel objects in the isolated lab

Run `sh scripts/bench-routes.sh --transaction` as root on the bench device.
The route guard rejects the host namespace and binds a private journal to the
unique lab router namespace identity. It owns only rule 9020 (labdata,
198.18.254.10/32, lookup 20220) and that table's single host route via lab-tun.
The journal must be armed and the timer ready prior to application. It refuses
foreign entries, removes the exact rule first and route second, and compares
the complete before/after IPv4 routing snapshots in the lab. No default
route, physical interface, fw4 rule, or UCI configuration is changed.
The independent test timer expires with the TUN still running; explicit
commit is preserved and an explicit bench release restores DIRECT. The
partial-application fixture tests recovery after route addition before rule
addition. This is a namespace-only test, not a persistent production route
guard; reboot destroys the lab namespaces by design. Live topology and
policy installation remain blocked.


## Beta010 shadow UCI transaction

Five actual configuration files are snapshotted in a private journal and
hashed; a distinct management-only trial candidate is generated and parsed
using UCI's alternate package names. The independent timer restores only
the private current/ shadow. The pending marker is durable before any
replacement, the lock serializes timer and commit, and recovery rejects
corrupt baselines or unexpected contents rather than touching foreign
files. A partially replaced shadow can be recovered in a fresh invocation.
The real source hash is checked independently. The guard deliberately
contains no operation targeting /etc/config for writes, no network/firewall
reload and no automatic host boot service. Actual live topology rollback,
including service reactivation and reboot handling, remains unqualified.

## Beta011 persistent system-config recovery rehearsal

The filesystem recovery primitive now replaces actual files at a controlled
private system-shaped path, preserving bytes and ownership/mode. Before
publishing state, it syncs the journal; each file replacement uses a
same-directory temporary file, verifies its metadata and bytes, syncs and
renames. Recovery checks all target files are either the known baseline
or candidate before writing any file; unknown content or metadata,
corruption, hardlinks and symlinks are refused. A fresh process can recover
the pending set. The optional START=05 init hook is deliberately outside
the installer overlay and operates only on explicitly marked private
journals. It records the actual boot ID after successful recovery. The
real system configuration is never a write target in this candidate.
Actual service reactivation, live boot ordering relative to system
services and physical management recovery must be verified before an
independently authorized live trial.

## Beta012 actual offline topology rollback

The separate live guard owns the fixed /root/nikas-live-topology journal,
the five named /etc/config files and an exact-checksummed temporary
START=05 boot hook. Only the local console with all Ethernet cables
disconnected can authorize activation. No other package installation
or inline policy is enabled.

A durable applying marker precedes replacements; each staged file is
synced, verified and renamed in the actual destination directory.
The timer is registered with procd and verified before applying. Respawn
reuses the original monotonic deadline; the lock serializes commit. A failed
activation or timeout restores files, verifies original metadata/bytes,
records reboot-pending and requests a controlled reboot. On new boot the
early guard verifies or restores baseline before normal startup and
records the new boot ID. A reboot during an unfinished application
restores baseline instead of enabling a new trial unintentionally.
No filesystem-wide atomicity is claimed: each rename is atomic and
recovery is replayable.

Explicit rollback from the physical console (or from the verified isolated
management SSH connection after an applied candidate) is available:
```sh
sh /root/nikas-live-topology/guard.sh rollback /root/nikas-live-topology
```
If data/metadata or staged UCI changes are foreign or backup is corrupt,
the guard refuses and leaves evidence. Do not clear the journal or flush
firewall. Use the independent console and verified off-board backup.
The first device test must allow timeout and prove complete restoration;
no actual live commit is implied by CI or a successful fixture test.

## Beta013 DIRECT profile

The separate DIRECT profile is identified and checksummed in the
persistent live journal. Its timer is 600 seconds, with procd respawn
retaining the original monotonic deadline. DIRECT commit is rejected
even through fresh management SSH. Only the exact five-file scope is
changed; the same proven beta012 restore/reboot/early recovery and close
mechanism is reused. Keep the physical console connected; actual test
peers must remain isolated and never connect an external uplink. If
management access is lost, wait for the deadline or call rollback
from the physical console. Restoration verifies the original bytes and
owner/group/mode before reboot; verify new boot and old management before
reconnecting the original WAN and LAN cables. No production installer
or inline policy permission is changed.
