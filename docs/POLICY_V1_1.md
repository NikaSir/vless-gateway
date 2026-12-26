# Routing policy 1.1 — beta007 bench candidate

The gateway is a dedicated NanoPi R5S, not an update to the upstream router. On first installation, verify the OS, sing-box with Clash API, three physical ports, existing topology, backup, console and bypass before applying anything. See DEPLOYMENT.md and ACCEPTANCE.md.

## Simplified initial configuration

Provider servers and our policy are independent. The built-in policy uses infrastructure exclusions first (private IPv4 and explicit local ranges, literal VLESS endpoint IPs), then BLOCK category-ads, the nine explicit PROXY suffixes (YouTube/Googlevideo/Ytimg, OpenAI/ChatGPT, GitHub/Githubusercontent, Instagram/Cdninstagram), local force-vless, force-direct, category-ru, resolve if needed, geoip-ru, then the existing selector. DNS follows this order for domain classification. The gateway DNS listener, dnsmasq forwarding and health probe use loopback port 15353; mDNS 5353 is not changed. Normal local DNS and backup resolver remain; test actual results, including cached DNS and fallbacks. Policy is IPv4 only. This is not a guarantee of matching every provider's JSON or iPhone data.

The initial Russian rule files remain pinned as in beta001; exact category-ads is from the same pinned SagerNet geosite commit. It is installed under rules/policy, independently of the periodically updated RU/override generation, and covered by the release SHA256 and per-file manifest. No automatic ads updates or claimed parity with Loyalsoldier DAT: a later verified release can synchronize data. Test category membership and select legitimate approved direct cloud endpoints after inspecting actual routes. Do not hard-code unverified cloud IPs.

## Safe server-list import

Keep saved provider exports in local root-only files (0600), not chat or Git. Supported: plain or base64-encoded lists of individual vless links, single Xray config/array of Xray configs containing compatible VLESS outbounds. The importer supports TCP/REALITY/Vision profiles with literal IPv4 addresses or valid ASCII DNS hostnames, Chrome (also the legacy default) and Firefox fingerprints, common key spellings, and disabled mux only. The hostname is preserved and the outbound bootstraps through the configured direct IPv4 DNS resolver, never the active VPN selector. The new UDP direct DNS server uses its native dialer (no detour to an empty direct outbound); encrypted DNS continues through the active selector. Client routing rules do not gain a domain bypass; literal endpoint IP exclusions remain unchanged. It refuses IPv6 literals, incompatible transports (including gRPC), chaining, active multiplexing, unsupported fingerprints and unknown operational settings. Multi-user/multi-endpoint outbounds are not flattened. It does not import provider DNS, routing, inbounds, balancers, scripts or subscription URLs; no network requests are made. Profile labels are not assumed to be accurate location evidence.

Inspect one or more files (repeat --input, indices run across all files in order):

    bin/gatewayctl import-list --input /root/provider-primary.json --input /root/provider-reserve.json

Output contains only indices, source-file number, compatibility and a fixed rejection reason when incompatible (e.g. `invalid_endpoint`, `unsupported_transport`, `unsupported_fingerprint`, `unsupported_parameter`, `unsupported_profile`). Confirm the Germany and Netherlands endpoints in the provider app, then explicitly select their compatible indices:

    mkdir -m 700 /root/nikas-import
    bin/gatewayctl import-list --input /root/provider-primary.json --input /root/provider-reserve.json --primary 1 --reserve 2 --output-dir /root/nikas-import

Indices 1 and 2 are examples, not implicit selections. The output is a new 0600 secrets.json in that staging directory; no active configuration is overwritten and no service starts. For first install provide the staged file using the existing --secrets-file option, after reviewing configuration and approval. For existing installed secrets, the installer deliberately preserves them; an explicit reviewed credential migration is a separate transaction. No provider JSON should be copied directly to config.json. The two fixed DE/NL slots preserve the established controller/API; arbitrary automatic multi-country selection and subscription URL refresh require a separately verified provider format and later work. The provider's automatic routing can be reviewed offline, but must not silently replace the accepted local rules.

## Mobile connection diagnostics

Use ordinary permitted connectivity available from the operator. Distinguish cellular registration, IP/session stability, direct reachable services and tested tunnel reachability. If mobile internet is limited by the operator, the fallback means direct access where available, not a way to restore blocked services. A single ping failure cannot prove physical link loss. Keep the upstream router unchanged until separate maintenance approval.

## Status

Candidate only. Full CI, the actual provider export format, appliance versions, egress proof, IPv4/DNS/failover and 24-hour stand testing must be confirmed before inline operation. This release intentionally does not auto-refresh provider credentials.
