#!/bin/bash
if [ ! $# -eq 1 ]; then
  echo "release numbers required, for example 1.95.0"
  exit "$?"
fi
RUST_VERSION="$1"
cd "release/$RUST_VERSION"
gh release create "$RUST_VERSION" --title "$RUST_VERSION" \
    rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz \
    rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.sha512.txt \
    rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.md5.txt \
    rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.sig \
    rust-$RUST_VERSION-i586.build.log \
    rust-$RUST_VERSION-i586.bootstrap.toml \
    ../../linic.asc
cd -
