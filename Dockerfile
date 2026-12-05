# Only the arguments used in FROM need to be declared before it.
ARG ARCHITECTURE
ARG TCL_VERSION
FROM linichotmailca/tcl-core-x86:$TCL_VERSION-$ARCHITECTURE
ARG CHANGE_ID
ARG RUST_VERSION
ARG CPU_CORES=8
WORKDIR /home/tc/tools/
COPY --chown=tc:staff tools/tce-load-build-requirements.sh .
RUN ./tce-load-build-requirements.sh
WORKDIR /home/tc/
RUN git clone --depth 1 --branch $RUST_VERSION https://github.com/rust-lang/rust
WORKDIR /home/tc/rust/
RUN git submodule update --init --recursive
ENV CFLAGS="-march=pentium"
ENV CXXFLAGS="-march=pentium"
ENV RUST_BACKTRACE=full
# See the comment in config.additional_settings.toml for more details about why tools is set.
RUN ./configure --set change-id=$CHANGE_ID \
    --set build.extended=true --set build.build=i686-unknown-linux-gnu \
    --set build.host=i586-unknown-linux-gnu --set build.target=i586-unknown-linux-gnu \
    --set build.tools='cargo, clippy' \
    --set llvm.cflags='-lz -fcf-protection=none' --set llvm.cxxflags='-lz -fcf-protection=none' \
    --set llvm.ldflags='-lz -fcf-protection=none' --set llvm.targets=X86 \
    --set llvm.download-ci-llvm=false
# Check the configuration.
RUN cat bootstrap.toml
# Tiny Core keeps its CA bundle under /usr/local/etc/ssl and cargo does not look there
# on its own, so point cargo, curl and Python at it explicitly.
# See "Certificate management" in README.md.
ENV CARGO_HTTP_CAINFO=/usr/local/etc/ssl/certs/ca-certificates.crt \
    SSL_CERT_FILE=/usr/local/etc/ssl/certs/ca-certificates.crt \
    SSL_CERT_DIR=/usr/local/etc/ssl/certs
# Fail in seconds rather than hours if the bundle cannot validate the hosts that
# x.py dist downloads from. No -f: only TLS or connection errors should fail this
# step, not HTTP status codes.
RUN for url in https://index.crates.io/config.json https://static.crates.io/ https://static.rust-lang.org/; do \
      curl -sS -o /dev/null --cacert "$CARGO_HTTP_CAINFO" "$url" || exit 1; \
    done
# I deactivated the RUN ./x.py check because of memory allocation of 131072 bytes failed error with rust 1.78
# RUN ./x.py check
# Build the rust tools and the full installer. dist.sh keeps the complete output in
# rust-$RUST_VERSION-i586.build.log and fails this step when x.py dist fails.
COPY --chown=tc:staff tools/dist.sh /home/tc/tools/
RUN /home/tc/tools/dist.sh rust-$RUST_VERSION-i586.build.log $CPU_CORES
# No ENTRYPOINT: tools/copy-artifacts.sh copies the artifacts out of a container that is
# created but never started. To look around: docker run -it --rm linichotmailca/rust-i586:<version> sh

