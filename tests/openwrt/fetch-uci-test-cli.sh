#!/bin/sh
# Exact core UCI CLI source from OpenWrt v24.10.2 package Makefile.
# Only this temporary test executable is built; not bundled on the router.
set -eu
out=$1
[ -d "$out" ] || mkdir -p "$out"
out=$(CDPATH='' cd -- "$out" && pwd)
case "$out" in /tmp/*) ;; *) echo 'Use a temporary test directory' >&2; exit 1;; esac
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT HUP INT TERM
commit=16ff0badbde7e17ec3bd1f827ffe45922956cf86
git -C "$work" init -q
git -C "$work" fetch -q --depth 1 https://github.com/openwrt/uci.git "$commit"
git -C "$work" checkout -q --detach FETCH_HEAD
[ "$(git -C "$work" rev-parse HEAD)" = "$commit" ]
printf '/* Release defaults: debug flags disabled. */\n' >"$work/uci_config.h"
(cd "$work"; cc -O2 -std=gnu99 -I. -o "$out/uci" cli.c libuci.c file.c util.c delta.c parse.c)
# Second executable exercises default shared staging semantics, but every
# default path is relocated to this private test directory, never the host.
mkdir -m 700 "$out/fixture" "$out/staged" "$out/conf" "$out/conf2"
sed -i  -e "s|^#define UCI_CONFDIR .*|#define UCI_CONFDIR \"$out/conf\"|"  -e "s|^#define UCI_SAVEDIR .*|#define UCI_SAVEDIR \"$out/staged\"|"  -e "s|^#define UCI_CONF2DIR .*|#define UCI_CONF2DIR \"$out/conf2\"|" "$work/uci.h"
(cd "$work"; cc -O2 -std=gnu99 -I. -o "$out/fixture/uci" cli.c libuci.c file.c util.c delta.c parse.c)
