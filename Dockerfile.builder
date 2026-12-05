# Builder image: Tiny Core with everything needed to compile Rust, and the build scripts.
# Local only (rust-i586-builder:$TCL_VERSION), never pushed. tools/build.sh runs
# tools/build-locally.sh in a container from it, with the source checkout and the build
# tree in a directory mounted from the host, so they never end up in an image.
ARG ARCHITECTURE
ARG TCL_VERSION
FROM linichotmailca/tcl-core-x86:$TCL_VERSION-$ARCHITECTURE
WORKDIR /home/tc/tools/
COPY --chown=tc:staff tools/tce-load-build-requirements.sh .
RUN ./tce-load-build-requirements.sh
# Copied after tce-load, so that editing a script does not reinstall the packages.
COPY --chown=tc:staff tools/ /home/tc/tools/
# Tiny Core keeps its CA bundle under /usr/local/etc/ssl and cargo does not look there
# on its own, so point cargo, curl and Python at it explicitly.
# See "Certificate management" in README.md.
ENV CARGO_HTTP_CAINFO=/usr/local/etc/ssl/certs/ca-certificates.crt \
    SSL_CERT_FILE=/usr/local/etc/ssl/certs/ca-certificates.crt \
    SSL_CERT_DIR=/usr/local/etc/ssl/certs
