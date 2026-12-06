#!/bin/sh

###################################################################
# Copyright (C) 2026  linic@hotmail.ca Subject to GPL-3.0 license.#
# https://github.com/linic/rust-i586                              #
###################################################################

##################################################################
# Run ./x.py dist from the current directory (the rust checkout).
# The output is shown live and a full copy is kept in LOG_FILE.
# Exits with the exit status of x.py: a plain
#   ./x.py dist | tee LOG_FILE
# exits with the status of tee and hides a failed build.
# Only .tar.gz archives are produced (the default is .tar.gz and
# .tar.xz): the release publishes the .tar.gz. configure cannot set
# this list (it would become the string "gz"), but x.py's own --set
# reads TOML values.
##################################################################

if [ ! $# -eq 2 ]; then
  echo "LOG_FILE and CPU_CORES are required. For example: ./dist.sh rust-1.95.0-i586.build.log 6"
  exit 1
fi
LOG_FILE="$1"
CPU_CORES="$2"
STATUS_FILE="$(mktemp)"

{
  PKG_CONFIG_ALLOW_CROSS=1 ./x.py dist --set 'dist.compression-formats=["gz"]' -j "$CPU_CORES" 2>&1
  echo $? > "$STATUS_FILE"
} | tee "$LOG_FILE"

STATUS="$(cat "$STATUS_FILE")"
rm -f "$STATUS_FILE"
exit "$STATUS"
