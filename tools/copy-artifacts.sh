#!/bin/sh

###################################################################
# Copyright (C) 2025  linic@hotmail.ca Subject to GPL-3.0 license.#
# https://github.com/linic/rust-i586                              #
###################################################################

##################################################################
# Copy the release artifacts out of the
# linichotmailca/rust-i586:$RUST_VERSION image into
# ./release/$RUST_VERSION/, then write the checksums and a
# detached GPG signature of the tarball.
# The container is only created, never started: docker cp works
# on a created container.
##################################################################

set -e

if [ ! $# -eq 1 ]; then
  echo "RUST_VERSION is required. For example: ./copy-artifacts.sh 1.95.0"
  exit 1
fi
RUST_VERSION=$1
IMAGE=linichotmailca/rust-i586:$RUST_VERSION
CONTAINER=rust-i586-extract
RELEASE_DIR=./release/$RUST_VERSION
TAR_GZ=rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz

mkdir -p "$RELEASE_DIR"
# Remove a container left behind by an interrupted run.
sudo docker rm -f "$CONTAINER" > /dev/null 2>&1 || true
# docker create needs a command when the image has no ENTRYPOINT or CMD. It is never run.
sudo docker create --name "$CONTAINER" "$IMAGE" sh > /dev/null
sudo docker cp "$CONTAINER:/home/tc/rust/build/dist/$TAR_GZ" "$RELEASE_DIR/$TAR_GZ"
sudo docker cp "$CONTAINER:/home/tc/rust/rust-$RUST_VERSION-i586.build.log" "$RELEASE_DIR/rust-$RUST_VERSION-i586.build.log"
sudo docker cp "$CONTAINER:/home/tc/rust/bootstrap.toml" "$RELEASE_DIR/rust-$RUST_VERSION-i586.bootstrap.toml"
sudo docker rm "$CONTAINER" > /dev/null

# Run from inside the release directory so the checksum files contain bare file names
# and `sha512sum -c` works wherever they are downloaded.
cd "$RELEASE_DIR"
sha512sum "$TAR_GZ" > "$TAR_GZ.sha512.txt"
md5sum "$TAR_GZ" > "$TAR_GZ.md5.txt"
gpg --detach-sign "$TAR_GZ"
ls -l
