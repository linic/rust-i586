# rust-i586

Builds a full Rust toolchain targeting `i586-unknown-linux-gnu` for use on the ThinkPad 560Z (Pentium II) running Tiny Core Linux. Rust's `i686-unknown-linux-gnu` target assumes a Pentium 4 (SSE2), which the Pentium II doesn't have (it has MMX but no SSE); the `i586` target assumes a plain Pentium.

The build runs inside a Docker container based on Tiny Core Linux 17.1/x86 (`TCL_VERSION` in the Makefile). The key configure flags are:

```sh
CFLAGS="-march=pentium"
CXXFLAGS="-march=pentium"
./configure \
    --set change-id=<CHANGE_ID> \
    --set build.extended=true \
    --set build.build=i686-unknown-linux-gnu \
    --set build.host=i586-unknown-linux-gnu \
    --set build.target=i586-unknown-linux-gnu \
    --set build.tools=cargo,clippy,rustdoc \
    --set llvm.cflags='-lz -fcf-protection=none' \
    --set llvm.cxxflags='-lz -fcf-protection=none' \
    --set llvm.ldflags='-lz -fcf-protection=none' \
    --set llvm.targets=X86 \
    --set llvm.download-ci-llvm=false \
    --set dist.src-tarball=false
```

`dist.src-tarball=false` skips the two source archives (`rustc-$V-src` and `rustc-$V-src-gpl`) that `x.py dist` builds by default; see "Rebuilding from source" below.

`tools/dist.sh` then runs `./x.py dist --set 'dist.compression-formats=["gz"]'`, so every package is compressed as `.tar.gz` only, instead of `.tar.gz` and `.tar.xz`. This setting is not in `bootstrap.toml`, because `configure` can't set a list for it.

The `i586` target comes from [Building Rust for a Pentium 2](https://ww1.thecodecache.net/projects/p2-rust/). The target could theoretically make Rust work on original Pentiums, but there is an open bug ([#93059](https://github.com/rust-lang/rust/issues/93059)) about CET opcodes on i586 processors.

### Rebuilding from source

The toolchain is built from the unmodified upstream source at the version's tag. To rebuild it, you need:

- the source: the Rust project's source tarball (`https://static.rust-lang.org/dist/rustc-$V-src.tar.xz`) or the git tag;
- the configuration: `rust-$V-i586.bootstrap.toml`, published in each GitHub release;
- the environment: Tiny Core 17.1/x86 with the packages in `tools/tce-load-build-requirements.sh`.

The build also downloads the previous stable Rust as its bootstrap compiler (listed with sha256 checksums in `src/stage0`). A rebuild gives the same toolchain functionally, but not byte for byte: Rust builds are not fully reproducible by default, and Tiny Core's 17.x packages change over time.

## Artifacts

### Downloading from GitHub releases

```sh
./tools/github-release-download.sh 1.93.0
```

### Docker Images

Available on Docker Hub:
[https://hub.docker.com/repository/docker/linichotmailca/rust-i586/general](https://hub.docker.com/repository/docker/linichotmailca/rust-i586/general)

From 1.96.0, the image is Tiny Core with the toolchain installed in `/usr/local` (without the documentation) and `compiletc` to link, so it can compile Rust programs directly:

```sh
docker run --rm -v "$PWD":/home/tc/src -w /home/tc/src linichotmailca/rust-i586:1.96.0 cargo build --release
```

The container runs as the image's `tc` user (see `docker run --rm linichotmailca/rust-i586:1.96.0 id`). If your project belongs to another uid, add `--user "$(id -u):$(id -g)" -e HOME=/tmp`.

The tarball is not in the image; get it from the GitHub release. Images up to 1.95.0 are the whole build tree instead (the 1.86.0 image takes ~42 GB pulled), with the tarball at `/home/tc/rust/build/dist/`.

## Building

`make build` — builds using Docker (default).
`make build-locally` — works inside a 32-bit Tiny Core Linux user space.
`make image` — only rebuilds the published image from `release/$RUST_VERSION`.

Approximate build times:
- `make build` for 1.99.1: 3h 11m on AMD Phenom II X6 + mechanical SATA + write-back settings + no src tarballs + no xz (build tree in a host directory)
- `make build` for 1.97.0: 4h 16m on AMD Phenom II X6 + mechanical SATA + write-back settings (build tree in a host directory)
- `make build` for 1.96.0: 3h 45m on AMD Phenom II X6 + mechanical SATA + write-back settings (build tree in a host directory)
- `make build` for 1.95.0: ~15h on AMD Phenom II X6 + mechanical SATA (build tree inside the image)
- `make build-locally` for 1.94.0: ~4h 48m on AMD Phenom II X6 + mechanical SATA
- `make build` for 1.86.0: ~3h 8m on AMD FX-9590 + SATA III SSD

The `CHANGE_ID` build arg maps to Rust's `change-id` in `bootstrap.toml`. The correct value for each release appears near the end of the build log (no error is thrown if it's wrong — the build just prints it). Update it in the `Makefile`; `tools/build.sh` writes `docker-compose.yml` from the Makefile values.

`make build` (`tools/build.sh`):

1. builds a local builder image (`Dockerfile.builder`): Tiny Core with the build requirements and the scripts;
2. runs `tools/build-locally.sh` in a container from it. The source checkout and the build tree go in `WORK_ROOT/RUST_VERSION` on the host (`WORK_ROOT` in the Makefile), not in an image. The directory is never deleted, and running `make build` again for the same version resumes the build;
3. `tools/copy-artifacts.sh` copies the tarball, its checksums, the build log (`rust-$V-i586.build.log`) and `rust-$V-i586.bootstrap.toml` into `release/$V/`, and signs the tarball;
4. builds the published image (`Dockerfile`, through `docker-compose.yml`) with the toolchain installed from `release/$V/`.

See `runbook/BUILD_AND_RELEASE.md` for the full procedure.

## Certificate management

During `x.py dist`, the build downloads from three hosts:

- cargo fetches crates from index.crates.io and static.crates.io;
- bootstrap downloads the stage0 toolchain from static.rust-lang.org, using curl.

`ca-certificates.tcz` installs Tiny Core's CA bundle at `/usr/local/etc/ssl/certs/ca-certificates.crt`. cargo does not find it there on its own, so `Dockerfile.builder` and `build-locally.sh` point `CARGO_HTTP_CAINFO`, `SSL_CERT_FILE` and `SSL_CERT_DIR` at it. Before the long build starts, `build-locally.sh` checks the three hosts against that bundle with curl, so a missing root CA fails the build in seconds instead of hours.

What gets downloaded is protected by hashes, not by certificate pinning. cargo checks every crate against the checksum in `Cargo.lock`, and bootstrap checks the stage0 tarballs against the sha256 values in `src/stage0`. Those hashes come from the `rust-lang/rust` clone at the release tag.

Up to 1.94.0, the build compared each server's live certificates with copies committed in `certificates/` and stopped when a server had rotated its certificate. That check was removed for 1.95.0: it guarded hosts the build doesn't download from, and it broke every time a leaf certificate was renewed. See `certificates/README.md`.

### If the TLS check fails

1. Save what each host presents: `tools/get-certificate.sh /tmp/certificates`.
2. Inspect a chain. `tools/show-cert-info.sh /tmp/certificates/<host>.crt` shows the first certificate, and `openssl crl2pkcs7 -nocrl -certfile /tmp/certificates/<host>.crt | openssl pkcs7 -print_certs -noout` lists them all.
3. If the chain ends in a root CA that is missing from `ca-certificates.tcz`, add that root in `Dockerfile.builder`: copy its PEM file into `/usr/local/share/ca-certificates/` and run `sudo update-ca-certificates`.

## Related projects

- [linic/docker-tcl-core-x86](https://github.com/linic/docker-tcl-core-x86) — base TCL Docker image
- [linic/openssl-i586](https://github.com/linic/openssl-i586) — OpenSSL build for i586
- [linic/tcl-core-rust-i586](https://github.com/linic/tcl-core-rust-i586) — repackages the output of this repo into `.tcz` extensions loadable by Tiny Core Linux

## Context

- [Tiny Core Linux Forum — ThinkPad 560Z Core Project](http://forum.tinycorelinux.net/index.php/topic,26359.msg170383.html#msg170383)

With the toolchain installed on TCL, it's possible to build Rust programs on the 560Z natively. Building is slow, but the Docker image contains the exact same compiler, so it is practical to build on a faster machine with the image (see "Docker Images" above) and copy the binaries to the 560Z.
