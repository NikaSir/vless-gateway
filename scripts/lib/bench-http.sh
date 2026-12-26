#!/bin/sh
# Create only the synthetic lab response within an already private directory.
prepare_lab_http_fixture() {
 mkdir "$1/www"
 printf '%s\n' NIKAS_LAB_OK > "$1/www/index.html"
 # uhttpd explicitly checks S_IROTH; only the synthetic payload is public.
 chmod 644 "$1/www/index.html"
}
