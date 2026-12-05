#!/bin/sh

###################################################################
# Copyright (C) 2025  linic@hotmail.ca Subject to GPL-3.0 license.#
# https://github.com/linic/rust-i586                              #
###################################################################

##################################################################
# The Docker build, in four steps:
# 1. Build the builder image: Tiny Core, the build requirements and
#    the scripts (Dockerfile.builder).
# 2. Run tools/build-locally.sh in a container from it, with the
#    source checkout and the build tree in WORK_ROOT/RUST_VERSION
#    on the host, so they never end up in an image.
# 3. Copy the release files into ./release/RUST_VERSION and sign
#    them (copy-artifacts.sh).
# 4. Build the published image, with the toolchain installed
#    (Dockerfile, through docker-compose.yml).
# The work directory is never deleted: running the same version
# again resumes the build.
##################################################################

PARAMETER_ERROR_MESSAGE="ARCHITECTURE CHANGE_ID CPU_CORES RUST_VERSION TCL_VERSION WORK_ROOT are required. For example: ./build.sh x86 148671 6 1.95.0 17.1 /mnt/sdb1/rust-i586-work"
if [ ! $# -eq 6 ]; then
  echo $PARAMETER_ERROR_MESSAGE
  exit 1
fi
ARCHITECTURE=$1
if [ $ARCHITECTURE != "x86" ]; then
  echo "ARCHITECTURE can only be x86 for now."
  exit 2
fi
CHANGE_ID=$2
CPU_CORES=$3
RUST_VERSION=$4
TCL_VERSION=$5
WORK_ROOT=$6

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILDER_IMAGE=rust-i586-builder:$TCL_VERSION
CONTAINER=rust-i586-build
WORK_DIR=$WORK_ROOT/$RUST_VERSION

# docker-compose.yml is always written from the arguments (the Makefile values), so
# the two cannot disagree. It builds the published image (step 4).
cat > docker-compose.yml << EOF
services:
  main:
    build:
      context: .
      additional_contexts:
        release: ./release/$RUST_VERSION
      args:
        - ARCHITECTURE=$ARCHITECTURE
        - RUST_VERSION=$RUST_VERSION
        - TCL_VERSION=$TCL_VERSION
      tags:
        - linichotmailca/rust-i586:$RUST_VERSION
        - linichotmailca/rust-i586:latest
      dockerfile: Dockerfile
EOF

echo "1. Building $BUILDER_IMAGE"
sudo docker build --progress=plain -f Dockerfile.builder \
  --build-arg ARCHITECTURE="$ARCHITECTURE" --build-arg TCL_VERSION="$TCL_VERSION" \
  -t "$BUILDER_IMAGE" .

echo "2. Building Rust $RUST_VERSION in $WORK_DIR"
# The work directory must belong to the tc user of the image.
TC_IDS="$(sudo docker run --rm "$BUILDER_IMAGE" sh -c 'echo "$(id -u):$(id -g)"')"
sudo mkdir -p "$WORK_DIR"
sudo chown "$TC_IDS" "$WORK_DIR"
# Remove the container of a previous failed run (kept so its logs could be read).
sudo docker rm -f "$CONTAINER" > /dev/null 2>&1 || true
sudo docker run -d --name "$CONTAINER" \
  -v "$WORK_DIR":/home/tc/work -e COMPILE_DIR=/home/tc/work \
  "$BUILDER_IMAGE" /home/tc/tools/build-locally.sh "$RUST_VERSION" "$CHANGE_ID" "$CPU_CORES" > /dev/null
echo "Running in container $CONTAINER. It keeps running if this terminal closes."
echo "Follow it with:   sudo docker logs -f $CONTAINER"
echo "Complete x.py log: $WORK_DIR/rust/rust-$RUST_VERSION-i586.build.log"
STATUS="$(sudo docker wait "$CONTAINER")"
if [ "$STATUS" != "0" ]; then
  echo "Build failed with exit status $STATUS. See: sudo docker logs $CONTAINER"
  echo "Run make build again to resume it."
  exit 3
fi
sudo docker rm "$CONTAINER" > /dev/null

echo "3. Copying and signing the release files"
"$SCRIPT_DIR/copy-artifacts.sh" "$RUST_VERSION" "$WORK_DIR"

echo "4. Building linichotmailca/rust-i586:$RUST_VERSION"
if ! sudo docker compose --progress=plain -f docker-compose.yml build; then
  echo "The image build failed. The release files are in ./release/$RUST_VERSION."
  echo "Fix the problem, then run: make image"
  exit 4
fi
