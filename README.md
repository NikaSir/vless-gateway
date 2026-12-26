# NikaS VLESS Gateway

Gateway foundation **1.0.0-beta008** for NanoPi R5S LTS 4+64 GB, FriendlyWrt 24.10.2 and sing-box 1.12.22. Routing policy 1.1 uses BLOCK → explicit PROXY → DIRECT after infrastructure exclusions; other IPv4 traffic follows Germany → Netherlands → DIRECT. The local list importer prepares supported VLESS/REALITY endpoints from saved lists or Xray profiles, including DNS hostnames and Chrome/Firefox TLS fingerprints; provider routing is never installed. The 1 GbE port is management only; NanoPi adds no SNAT/masquerade.

## Scope boundary

This repository contains the gateway itself: host provisioning, network/service configuration, deployment logic, diagnostics, backup/restore procedures, and operational documentation.

The Home Assistant integration is a separate product and lives in **`NikaSir/ha-vless-gateway`**. Home Assistant-specific code must not be mixed into this repository.

## Target platform

Only NanoPi R5S is supported. This is a bench-validation candidate: real-device acceptance, physical bypass and a 24-hour soak are required before release/household deployment.

- [Policy and subscription import](docs/POLICY_V1_1.md)
- [Deployment](docs/DEPLOYMENT.md)
- [Acceptance gates](docs/ACCEPTANCE.md)
- [Rollback and bypass](docs/ROLLBACK.md)
- [API v1](docs/API.md)
- [Operations](docs/OPERATIONS.md)

Build with Go 1.27.2, Python/jsonschema and ShellCheck:

```sh
export SING_BOX_BIN=$(sh scripts/fetch-sing-box-checker.sh amd64)
make verify
python3 scripts/check_contracts.py
sh tests/openwrt/check_overlay.sh
sh scripts/package.sh
sh tests/package/check_archive.sh
```

The versioned ARM64 archive, per-file manifest and SHA-256 record appear in dist/. The OS and sing-box remain prerequisites; production credentials are never packaged.

## Repository policy

- Default branch: `main`.
- No private keys, UUIDs, server credentials, subscription URLs, access tokens, `.env` files, or production configuration containing secrets may be committed.
- Example configuration must use unmistakable placeholders.
- Deployment changes must be reproducible and reversible.
- Shared contribution/security defaults are inherited from `NikaSir/.github` unless overridden here.

## Target layout

```text
config/
docs/
scripts/
cmd/
internal/
openwrt/
tests/
.github/workflows/
```

Beta008 is a bench-only safety candidate: generated TUN never configures the host firewall or routes. Run `sh scripts/bench-routes.sh` as root on the separate NanoPi. The lab creates three private network namespaces, exercises explicit destination-scoped routing, checks management and DIRECT recovery after SIGKILL, and removes its namespaces with an independent timer. Live topology application and inline policy installation are intentionally blocked; the production route backend remains unaccepted.
