#!/bin/sh

###################################################################
# Copyright (C) 2026  linic@hotmail.ca Subject to GPL-3.0 license.#
# https://github.com/linic/rust-i586                              #
###################################################################

usage()
{
  echo "usage"
  REQUIRED_ARGUMENTS="RUST_VERSION CHANGE_ID CPU_CORES (see Makefile)"
  CALL_EXAMPLE="./build-locally.sh 1.95.0 148671 6"
  echo "$REQUIRED_ARGUMENTS"
  echo "For example: $CALL_EXAMPLE"
  echo "Note: consider running this in tmux to easily fix issues."
  return 2
}

git_clone_rust()
{
  git clone --depth 1 --branch $RUST_VERSION https://github.com/rust-lang/rust
  cd "$RUST_GIT_DIR"
  git submodule update --init --recursive
}

build()
{
  cd "$RUST_GIT_DIR"
  export CFLAGS="-march=pentium"
  export CXXFLAGS="-march=pentium"
  export RUST_BACKTRACE=full
  # See the comment in config.additional_settings.toml for more details about why tools is set.
  ./configure --set change-id=$CHANGE_ID \
    --set build.extended=true --set build.build=i686-unknown-linux-gnu \
    --set build.host=i586-unknown-linux-gnu --set build.target=i586-unknown-linux-gnu \
    --set build.tools='cargo, clippy' \
    --set llvm.cflags='-lz -fcf-protection=none' --set llvm.cxxflags='-lz -fcf-protection=none' \
    --set llvm.ldflags='-lz -fcf-protection=none' --set llvm.targets=X86 \
    --set llvm.download-ci-llvm=false
  # Check the configuration.
  cat bootstrap.toml
  # Tiny Core keeps its CA bundle under /usr/local/etc/ssl and cargo does not look there
  # on its own, so point cargo, curl and Python at it explicitly (same as the Dockerfile).
  export CARGO_HTTP_CAINFO=/usr/local/etc/ssl/certs/ca-certificates.crt
  export SSL_CERT_FILE=/usr/local/etc/ssl/certs/ca-certificates.crt
  export SSL_CERT_DIR=/usr/local/etc/ssl/certs

  # I deactivated the RUN ./x.py check because of memory allocation of 131072 bytes failed error with rust 1.78
  # RUN ./x.py check
  # Build the rust tools and the full installer. dist.sh keeps the complete output in
  # the log and returns the exit status of x.py, so a failed build stops here.
  BUILD_LOG="rust-$RUST_VERSION-i586.build.log"
  "$COMPILE_DIR/dist.sh" "$BUILD_LOG" "$CPU_CORES" || return $?

  # Creating the release dir and copying the files in it (same names as tools/copy-artifacts.sh).
  RELEASE_DIR="$COMPILE_DIR/release"
  RUST_TAR_GZ="rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz"
  mkdir -pv "$RELEASE_DIR"
  cp "$RUST_GIT_DIR/build/dist/$RUST_TAR_GZ"  "$RELEASE_DIR/"
  cp "$RUST_GIT_DIR/$BUILD_LOG" "$RELEASE_DIR/"
  cp "$RUST_GIT_DIR/bootstrap.toml" "$RELEASE_DIR/rust-$RUST_VERSION-i586.bootstrap.toml"
  cd "$RELEASE_DIR"
  sha512sum "$RUST_TAR_GZ" > "$RUST_TAR_GZ.sha512.txt"
  md5sum "$RUST_TAR_GZ" > "$RUST_TAR_GZ.md5.txt"
}

main()
{
  if [ ! $# -eq 3 ]; then
    usage "$@"
    exit "$?"
  fi
  
  RUST_VERSION="$1"
  CHANGE_ID="$2"
  CPU_CORES="$3"
  COMPILE_DIR="/home/tc/rust-$RUST_VERSION-i586"
  RUST_GIT_DIR="$COMPILE_DIR/rust"
  mkdir -pv "$COMPILE_DIR"

  # Only copy if we are not in the $COMPILE_DIR because we're likely in the git dir.
  if [ "$PWD" != "$COMPILE_DIR" ]; then
    cp -rv tools/* "$COMPILE_DIR/"
    sudo chown tc:staff "$COMPILE_DIR"/*
    echo "Required files have been copied to $COMPILE_DIR"
    echo "#!/bin/sh" > "$COMPILE_DIR/retry.sh"
    echo "./build-locally.sh $RUST_VERSION $CHANGE_ID $CPU_CORES" >> "$COMPILE_DIR/retry.sh"
    chmod +x "$COMPILE_DIR/retry.sh"
    echo "If the build was to fail, retry it running $COMPILE_DIR/retry.sh"
  fi

  cd "$COMPILE_DIR"
  ./tce-load-build-requirements.sh
  git_clone_rust

  build
  exit "$?"
}

main "$@"
