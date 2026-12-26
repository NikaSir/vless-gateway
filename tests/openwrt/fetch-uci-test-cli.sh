#!/bin/sh
# Exact core UCI CLI source from OpenWrt v24.10.2 package Makefile.
# Only this temporary test executable is built; not bundled on the router.
set -eu
out=$1
[ -d "$out" ] || mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT HUP INT TERM
commit=16ff0badbde7e17ec3bd1f827ffe45922956cf86
git -C "$work" init -q
git -C "$work" fetch -q --depth 1 https://github.com/openwrt/uci.git "$commit"
git -C "$work" checkout -q --detach FETCH_HEAD
[ "$(git -C "$work" rev-parse HEAD)" = "$commit" ]
printf '/* Release defaults: debug flags disabled. */\n' >"$work/uci_config.h"
(cd "$work"; cc -O2 -std=gnu99 -I. -o "$out/uci" cli.c libuci.c file.c util.c delta.c parse.c)
