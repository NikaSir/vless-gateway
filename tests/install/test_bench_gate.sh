#!/bin/sh
# Test only the early rejection; no configuration, backup or topology writes.
set -eu
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
root=$(mktemp -d)
trap 'rm -r "$root"' EXIT HUP INT TERM
mkdir "$root/bin"
printf '%s\n' '#!/bin/sh' 'echo 0' > "$root/bin/id"
chmod 700 "$root/bin/id"
if PATH="$root/bin:$PATH" NIKAS_ROOT="$root" sh "$repo/scripts/install.sh" --config-dir /not-present --stage policy --apply-network >"$root/result" 2>&1; then exit 1; fi
grep -q 'inline policy is blocked pending bench acceptance' "$root/result"
test ! -e "$root/etc"
if PATH="$root/bin:$PATH" NIKAS_ROOT=/ sh "$repo/scripts/install.sh" --config-dir /not-present --stage direct --apply-network >"$root/result" 2>&1; then exit 1; fi
grep -q 'live topology application is blocked pending bench acceptance' "$root/result"
