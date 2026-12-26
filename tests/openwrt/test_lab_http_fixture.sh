#!/bin/sh
set -eu
umask 077
repo=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
# shellcheck source=scripts/lib/bench-http.sh
. "$repo/scripts/lib/bench-http.sh"
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT HUP INT TERM
prepare_lab_http_fixture "$work"
[ "$(stat -c %a "$work")" = 700 ]
[ "$(stat -c %a "$work/www")" = 700 ]
[ "$(stat -c %a "$work/www/index.html")" = 644 ] || {
 echo 'Synthetic HTTP response must be world-readable for uhttpd' >&2
 exit 1
}
grep -qx NIKAS_LAB_OK "$work/www/index.html"
echo HTTP_FIXTURE_OK
