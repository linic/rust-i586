#!/bin/sh

###################################################################
# Copyright (C) 2025  linic@hotmail.ca Subject to GPL-3.0 license.#
# https://github.com/linic/rust-i586                              #
###################################################################

##################################################################
# Download a rust-i586 release from GitHub into the current
# directory and verify its checksums and signature.
# Since 1.95.0 the build log and bootstrap.toml are named
# rust-$V-i586.build.log and rust-$V-i586.bootstrap.toml; older
# releases use the previous names, which are tried as a fallback.
# Some releases (1.93.1, 1.94.0) have no signature; for those only
# the checksums are checked.
##################################################################

set -e

if [ ! $# -eq 1 ]; then
  echo "RUST_VERSION is required. For example: ./github-release-download.sh 1.95.0"
  exit 1
fi
RUST_VERSION="$1"
BASE_URL="https://github.com/linic/rust-i586/releases/download/$RUST_VERSION"
TAR_GZ="rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz"

download()
{
  wget -q "$BASE_URL/$1" && echo "Downloaded $1"
}

for FILE in "$TAR_GZ" "$TAR_GZ.sha512.txt" "$TAR_GZ.md5.txt"; do
  download "$FILE"
done
download "rust-$RUST_VERSION-i586.build.log" \
  || download "rust-$RUST_VERSION-i586-build-log.txt" \
  || echo "No build log found for $RUST_VERSION."
download "rust-$RUST_VERSION-i586.bootstrap.toml" \
  || download "$TAR_GZ.bootstrap.toml" \
  || echo "No bootstrap.toml found for $RUST_VERSION."

sha512sum -c "$TAR_GZ.sha512.txt"
md5sum -c "$TAR_GZ.md5.txt"

if download "$TAR_GZ.sig" && download linic.asc; then
  # linic.asc comes from the same release, so this only shows that the tarball matches
  # the signature. To trust it, compare the key fingerprint with one obtained another way.
  gpg --import linic.asc
  gpg --verify "$TAR_GZ.sig" "$TAR_GZ"
else
  echo "No signature published for $RUST_VERSION; only the checksums were checked."
fi
