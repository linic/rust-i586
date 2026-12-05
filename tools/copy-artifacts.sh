#!/bin/sh

###################################################################
# Copyright (C) 2025  linic@hotmail.ca Subject to GPL-3.0 license.#
# https://github.com/linic/rust-i586                              #
###################################################################

##################################################################
# Copy the release files of a finished build from WORK_DIR/release
# into ./release/$RUST_VERSION/, check the checksums that the build
# wrote, and sign the tarball.
##################################################################

set -e

if [ ! $# -eq 2 ]; then
  echo "RUST_VERSION and WORK_DIR are required. For example: ./copy-artifacts.sh 1.96.0 /mnt/sdb1/rust-i586-work/1.96.0"
  exit 1
fi
RUST_VERSION=$1
SOURCE_DIR=$2/release
RELEASE_DIR=./release/$RUST_VERSION
TAR_GZ=rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz

mkdir -p "$RELEASE_DIR"
for FILE in "$TAR_GZ" "$TAR_GZ.sha512.txt" "$TAR_GZ.md5.txt" \
    "rust-$RUST_VERSION-i586.build.log" "rust-$RUST_VERSION-i586.bootstrap.toml"; do
  cp "$SOURCE_DIR/$FILE" "$RELEASE_DIR/"
done

# The checksum files contain bare file names, so they are checked from inside the directory.
cd "$RELEASE_DIR"
sha512sum -c "$TAR_GZ.sha512.txt"
md5sum -c "$TAR_GZ.md5.txt"
gpg --yes --detach-sign "$TAR_GZ"
ls -l
