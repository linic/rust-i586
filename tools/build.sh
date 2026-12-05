#!/bin/sh

###################################################################
# Copyright (C) 2025  linic@hotmail.ca Subject to GPL-3.0 license.#
# https://github.com/linic/rust-i586                              #
###################################################################

##################################################################
# Build the linichotmailca/rust-i586:$RUST_VERSION image, then
# copy the release artifacts out of it with copy-artifacts.sh.
##################################################################

PARAMETER_ERROR_MESSAGE="ARCHITECTURE CHANGE_ID CPU_CORES RUST_VERSION TCL_VERSION are required. For example: ./build.sh x86 148671 6 1.95.0 17.1"
if [ ! $# -eq 5 ]; then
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

set -e

# docker-compose.yml is always written from the arguments (the Makefile values), so
# the two cannot disagree.
cat > docker-compose.yml << EOF
services:
  main:
    build:
      context: .
      args:
        - ARCHITECTURE=$ARCHITECTURE
        - CHANGE_ID=$CHANGE_ID
        - CPU_CORES=$CPU_CORES
        - RUST_VERSION=$RUST_VERSION
        - TCL_VERSION=$TCL_VERSION
      tags:
        - linichotmailca/rust-i586:$RUST_VERSION
        - linichotmailca/rust-i586:latest
      dockerfile: Dockerfile
EOF

if sudo docker compose --progress=plain -f docker-compose.yml build; then
  echo "Build succeeded."
else
  echo "Build failed!"
  exit 3
fi
"$(dirname "$0")/copy-artifacts.sh" "$RUST_VERSION"
