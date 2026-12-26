# Beta013: isolated routed DIRECT traffic

Goal: prove actual two-port IPv4 forwarding without NAT or VPN, retaining
the separately qualified physical management path and timed real rollback.
The successful beta012 management-only profile remains selectable unchanged.
No home network, WAN route, upstream router configuration or policy
installation is authorized. All three ports must be unplugged at physical
console preflight. The direct profile is a separate explicit activation
and cannot be committed in beta013.

Topology: eth0 management 192.0.2.1/30, authorized laptop 192.0.2.2;
eth1 upstream 198.18.254.1/30, isolated test server 198.18.254.2;
eth2 downstream 198.18.254.5/30, isolated client 198.18.254.6.
Both endpoint routes are scoped to the peer test address (no default
gateway). Both are distinct, physically isolated devices or independent
VM/network stacks, not two aliases in one operating system. Management
can be verified separately (or concurrently with an independent third
client). The upstream must have a return route to the downstream host.
No masquerading; only downstream IPv4 echo-request and TCP 8080 to that
one upstream address are allowed; established replies permitted by fw4.
Default forward reject, no management from either data port, no forwarding
from management, no DHCP/DHCPv6/RA or DNS serving. IPv6 transit remains
rejected. No default route, no VPN/TUN, no production addresses.

Reuse the beta012 fixed persistent journal, checksummed early boot
handler, independently supervised timer and verified physical console.
Direct profile gets ten minutes; the existing management test retains
five minutes. Verify real fw4 generated chains, exact permitted rule
comments, data addresses and forwarding before declaring active. Timer
expiry restores the five original files and reboots; no commit is
permitted for this direct-only trial. Retain the off-board backup and
disconnect isolated test cables before returning original cables.

Tests: actual pinned UCI parser verifies both profiles, original auth,
source hashes/metadata and staged edits. A real isolated Linux kernel
network namespace fixture derives the specific allowed flow from the
actual parsed profile, models firewall rules explicitly (not fw4 itself),
checks positive TCP/ICMP, observed original source/no NAT, forbidden
port/reverse/management transit and data-side access. Real fw4 and
physical port forwarding/rollback require on-device acceptance.
