import hashlib
import json
from pathlib import Path, PurePosixPath
import struct
import sys
import tarfile

repo = Path(__file__).resolve().parents[2]
version = (repo / "VERSION").read_text().strip()
assert version, "VERSION is empty"
archive_name = f"nikas-vless-gateway-{version}-aarch64.tar.gz"
archive = Path(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1] else repo / "dist" / archive_name
assert archive.name == archive_name, f"Expected {archive_name}, got {archive.name}"
expected = archive.with_suffix(archive.suffix + ".sha256").read_text().split()[0]
assert hashlib.sha256(archive.read_bytes()).hexdigest() == expected
with tarfile.open(archive) as tar:
    members = {}
    for m in tar.getmembers():
        name = m.name.removeprefix("./")
        assert not name.startswith("/") and ".." not in PurePosixPath(name).parts
        assert m.uid == 0 and m.gid == 0
        assert name not in members
        members[name] = m
    manifest = json.load(tar.extractfile(members["manifest.json"]))
    assert manifest["version"] == version
    assert tar.extractfile(members["VERSION"]).read().decode().strip() == version
    for m in members.values():
        assert m.mtime == manifest["source_date_epoch"]
    for path, checksum in manifest["files"].items():
        assert hashlib.sha256(tar.extractfile(members[path]).read()).hexdigest() == checksum
    for path in ("bin/gatewayd", "bin/gatewayctl"):
        m = members[path]
        assert m.mode & 0o111
        data = tar.extractfile(m).read()
        assert data[:4] == b"\x7fELF" and struct.unpack_from("<H", data, 18)[0] == 183
        assert version.encode() in data, f"Expected version {version} in {path}"
    assert members["rules/current"].linkname == "generations/initial"
    ads = "rules/policy/category-ads.srs"
    pin = json.loads((repo / "tools/rules.lock.json").read_text())["category-ads"]
    data = tar.extractfile(members[ads]).read()
    assert len(data) == pin["bytes"] and hashlib.sha256(data).hexdigest() == pin["sha256"]
    assert ads in manifest["files"]
    assert "rules/generations/initial/category-ads.srs" not in members
    assert "config/examples/secrets.example.json" in members
    assert "etc/nikas-vless/secrets.json" not in members
    assert "scripts/bench-routes.sh" in manifest["files"]
    assert "scripts/lib/bench-http.sh" in manifest["files"]
    assert "scripts/bench-rollback-guard.sh" in manifest["files"]
    assert "scripts/bench-rollback-init" in manifest["files"]
    assert "scripts/bench-route-guard.sh" in manifest["files"]
    assert "scripts/bench-topology-guard.sh" in manifest["files"]
    assert "scripts/bench-host-recovery.sh" in manifest["files"]
    assert "scripts/bench-host-recovery-init" in manifest["files"]
    assert "scripts/live-topology-guard.sh" in manifest["files"]
    assert "scripts/live-topology-init" in manifest["files"]
    assert "scripts/live-single-vless.sh" in manifest["files"]
    assert "scripts/lib/single-trial-route.sh" in manifest["files"]
    assert "scripts/direct-test-server.py" in manifest["files"]
    assert "openwrt/etc/init.d/nikas-live-topology-guard" not in members
    assert "openwrt/etc/init.d/nikas-host-recovery-bench" not in members
    assert "openwrt/etc/init.d/nikas-rollback-bench" not in members
print("ARM64 archive content, metadata and checksums valid")
