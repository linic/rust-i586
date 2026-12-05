# Published image (linichotmailca/rust-i586:$RUST_VERSION): Tiny Core with the i586 Rust
# toolchain installed in /usr/local and a C toolchain to link with, ready to compile Rust
# programs. The toolchain comes from release/$RUST_VERSION, passed as the "release" build
# context (see docker-compose.yml). The tarball itself is not in the image: it is published
# in the GitHub release.
ARG ARCHITECTURE
ARG TCL_VERSION
FROM linichotmailca/tcl-core-x86:$TCL_VERSION-$ARCHITECTURE
ARG RUST_VERSION
# compiletc: rustc links programs with cc (gcc and binutils).
# openssl: cargo needs libssl.so.3 and libcrypto.so.3.
# ca-certificates: the CA bundle cargo uses to download crates (openssl.tcz does not pull it).
RUN tce-load -wi compiletc.tcz openssl.tcz ca-certificates.tcz
# Install from the tarball through a bind mount, so that the ~230 MB archive never becomes
# a layer. The documentation (rust-docs, rust-docs-json-preview, ~850 MB) is left out.
RUN --mount=type=bind,from=release,target=/tmp/release \
    tar -xzf /tmp/release/rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz -C /tmp \
    && sudo sh /tmp/rust-$RUST_VERSION-i586-unknown-linux-gnu/install.sh --prefix=/usr/local \
       --without=rust-docs,rust-docs-json-preview \
    && rm -rf /tmp/rust-$RUST_VERSION-i586-unknown-linux-gnu
# Same CA bundle settings as the builder, for cargo downloading crates in this image.
ENV CARGO_HTTP_CAINFO=/usr/local/etc/ssl/certs/ca-certificates.crt \
    SSL_CERT_FILE=/usr/local/etc/ssl/certs/ca-certificates.crt \
    SSL_CERT_DIR=/usr/local/etc/ssl/certs
# Check that the toolchain runs and can link a program. rustdoc and clippy are only
# reported: toolchains up to 1.95.0 were built without them.
RUN rustc -vV && cargo -V \
    && (rustdoc -V || echo "rustdoc: not in this toolchain") \
    && (cargo clippy -V || echo "clippy: not in this toolchain") \
    && cd /tmp && cargo new --vcs none hello && cd hello \
    && cargo build --offline && ./target/debug/hello \
    && cd /tmp && rm -rf hello
WORKDIR /home/tc
