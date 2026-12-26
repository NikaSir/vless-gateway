# NanoPi R5S deployment

Supported: NanoPi R5S LTS 4+64 GB, FriendlyWrt 24.10.2, sing-box 1.12.22 with Clash API. Build 1.0.0-beta006 is a bench candidate, not an OS image. Keep local console access and the labeled physical bypass cable available.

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

Expected: 1.0.0-beta006, sing-box 1.12.22 with with_clash_api, and preflight validated. Hardware, overlap or reserved-resource errors stop deployment. The private sing-box DNS listener is now 127.0.0.1:15353 (TCP and UDP), forwarded first by dnsmasq and checked by gatewayd; multicast DNS on 5353 remains untouched. Live preflight briefly probes both bind protocols and refuses an occupied port, including managed upgrades; review and stop only the owned gateway service during a separately authorized maintenance window if needed, never an unrelated service. An inventory-file simulation is not live socket evidence. No live configuration changed; rollback here is to leave the current system in service.

Prepare local files:

```sh
sh scripts/install.sh --config-dir /root/nikas-prepared --secrets-file /root/nikas-prepared/secrets.json --stage direct
```

Expected: a timestamped backup and exact restore command, validated config, and /etc/nikas-vless/network-plan/. Save the printed rollback command locally and inspect the plan. Existing secrets are preserved; independent API/Clash tokens are generated locally.

## Beta006 isolated route acceptance only

The beta005 on-device auto_route/auto_redirect trial lost SSH. Source review of sing-tun v0.7.11 and physical inspection confirmed a persistent OpenWrt include (`/etc/nftables.d/0-sing-box-auto-redirect.nft`) plus four fw4 rules survived reboot. This proves an incomplete cleanup; the exact cause of the lockout was not captured. The file was moved to a local recovery backup and a clean reboot verified no test rules. Do not repeat host auto_redirect, clone fw4 into a network namespace (the filesystem is still shared), or reload fw4 from an unprotected SSH trial.

Beta006 generates a TUN without auto_route or auto_redirect. It blocks live `--apply-network` and policy installation until an explicit production route backend and management rollback have been accepted. Do not upgrade a working gateway with this bench build. The prior installation runbooks are not authorization to apply policy. For this stage, extract the candidate into a new private `/tmp` directory, verify its hash and version, and run only:

```sh
sh scripts/bench-routes.sh
```

This test creates only private network namespaces (client/router/upstream), using synthetic IPv4 addresses and local HTTP, without provider data or a physical interface. An independent 60-second deadline removes the namespaces even if the orchestrator dies. It applies a single destination-scoped IPv4 rule to the virtual data ingress, verifies a real TUN route and management traffic, kills sing-box and verifies new DIRECT sessions, and compares host routes/rules/nft table names. Expected: BEFORE_DIRECT_OK, DURING_TUN_OK, CHILD_FAILURE_DIRECT_OK, AFTER_DIRECT_OK, HOST_UNCHANGED. CI also kills the orchestrator to check the independent watchdog. No inline production behavior is accepted by these checks.

Do not proceed to inline DIRECT or policy until the management access design, separate timed rollback, and physical bypass have been independently verified and specifically approved. Preserve the existing working Keenetic configuration and PR state.
