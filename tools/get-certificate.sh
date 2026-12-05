#!/bin/sh

###################################################################
# Copyright (C) 2025  linic@hotmail.ca Subject to GPL-3.0 license.#
# https://github.com/linic/rust-i586                              #
###################################################################

##################################################################
# Diagnostic tool, not used by the build.
# Saves the TLS certificate chain that each host contacted by the
# build presents, one file per host, to inspect with
# show-cert-info.sh or cat-cert-info.sh. Useful when the TLS check
# in tools/build-locally.sh fails. See "Certificate management" in
# README.md.
##################################################################

if [ ! $# -eq 1 ]; then
  echo "OUTPUT_DIR is required. For example: ./get-certificate.sh /tmp/certificates"
  exit 1
fi
OUTPUT_DIR="$1"
mkdir -p "$OUTPUT_DIR"

# index.crates.io and static.crates.io: cargo, during x.py dist.
# static.rust-lang.org: bootstrap, to download the stage0 toolchain.
# github.com: git clone of rust-lang/rust and its submodules.
for HOST in index.crates.io static.crates.io static.rust-lang.org github.com; do
  echo "Q" | openssl s_client -showcerts -servername "$HOST" "$HOST:443" 2>&1 \
    | sed -n '/-BEGIN CERTIFICATE-/,/-END CERTIFICATE-/p' > "$OUTPUT_DIR/$HOST.crt"
  echo "$OUTPUT_DIR/$HOST.crt: $(grep -c 'BEGIN CERTIFICATE' "$OUTPUT_DIR/$HOST.crt") certificate(s)"
done
