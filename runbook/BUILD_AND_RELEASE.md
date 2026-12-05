# Build and Release Runbook

Step-by-step commands for building and releasing `rust-i586`.

Before starting, read `notes/DOCKER.md` for Docker-specific surprises (artifacts from a created
container, slow HDD, BuildKit log clipping, corrupted cache).

---

## 0. Pre-flight checks

`tools/build.sh` writes `docker-compose.yml` from the Makefile values, so the Makefile is the one to edit.
If you run `docker compose` by hand (step 1), check that the committed `docker-compose.yml` matches.

```sh
# Confirm the versions match the target release
grep "RUST_VERSION\|CHANGE_ID\|TCL_VERSION" Makefile docker-compose.yml

# Confirm you are on a feature branch, not main
git branch --show-current
```

---

## 1. Start the build

```sh
# From the repo root. Log goes to /tmp for monitoring.
RUST_VERSION=1.95.0
sudo docker compose --progress=plain -f docker-compose.yml build \
    2>&1 | tee /tmp/rust-i586-build-$RUST_VERSION-rN.log &
BUILD_PID=$!
echo "Build PID: $BUILD_PID"
```

Or use `make build`, which runs the build and then step 5 (`tools/copy-artifacts.sh`), including
the GPG signature. That step waits for the key passphrase after 10–15 hours of building.

---

## 2. Monitor the build

The `x.py dist` step takes 10–15 hours. The BuildKit log buffer fills after ~2 MiB of output
per RUN step and silently stops logging. Use these checks rather than watching the log file.

```sh
# Process alive?
ls /proc/$BUILD_PID 2>/dev/null && echo "running" || echo "done"

# Log growth (will plateau when buffer fills — that's normal)
wc -l /tmp/rust-i586-build-$RUST_VERSION-rN.log
tail -5 /tmp/rust-i586-build-$RUST_VERSION-rN.log

# Disk activity on the Docker HDD (sdb1)
awk '/sdb1/{print "writes:",$8,"sectors:",$10,"ios_in_progress:",$12}' /proc/diskstats

# Image updated? (only changes when Docker commits the final layer)
docker images --format "{{.Repository}}:{{.Tag}}\t{{.ID}}\t{{.CreatedAt}}" | grep rust-i586
```

Build is done when: process exits AND image timestamp is newer than the start time.

---

## 3. Confirm success and check CHANGE_ID

```sh
# The build fails when x.py dist fails (tools/dist.sh), so check the end of the log
tail -20 /tmp/rust-i586-build-$RUST_VERSION-rN.log

# Verify image was created
docker inspect linichotmailca/rust-i586:$RUST_VERSION \
    --format "ID: {{.Id}}\nCreated: {{.Created}}\nSize: {{.Size}}"

# Confirm CHANGE_ID is current for this Rust version
# (last entry in CONFIG_CHANGE_HISTORY array = correct value; no update needed if it matches Makefile)
gh api "repos/rust-lang/rust/contents/src/bootstrap/src/utils/change_tracker.rs?ref=$RUST_VERSION" \
    --jq '.content' | base64 -d | grep "change_id:" | tail -3
```

If the last `change_id` in the file matches `CHANGE_ID` in the Makefile, no update is needed.
If it differs, update `CHANGE_ID=` in the `Makefile` (and `docker-compose.yml` if you build with compose by hand).

---

## 4. Extract artifacts, write checksums and sign

```sh
tools/copy-artifacts.sh $RUST_VERSION
```

This creates a container from `linichotmailca/rust-i586:$RUST_VERSION` without starting it, and copies
these files into `release/$RUST_VERSION/`:

- `rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz`
- `rust-$RUST_VERSION-i586.build.log` (the complete log; the BuildKit output is clipped)
- `rust-$RUST_VERSION-i586.bootstrap.toml`

It then removes the container and writes `….tar.gz.sha512.txt`, `….tar.gz.md5.txt` and `….tar.gz.sig`.
GPG requires 's key passphrase.

---

## 5. Verify the release files

```sh
cd release/$RUST_VERSION
ls -lh
sha512sum -c rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.sha512.txt
md5sum -c rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.md5.txt
gpg --verify rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.sig rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz
tar -tzf rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz | head -10
grep -n "Updating crates.io index" rust-$RUST_VERSION-i586.build.log | head -1
tail -5 rust-$RUST_VERSION-i586.build.log
cd -
```

---

## 6. Push Docker image

Docker Hub credentials must be active (`docker login`).
Pushing an existing version tag replaces it. Its digest changes, so mention that in the release notes.

```sh
docker push linichotmailca/rust-i586:$RUST_VERSION
docker push linichotmailca/rust-i586:latest
```

---

## 7. Publish the GitHub release

Release files go to GitHub Releases, not into git: `release/` is in `.gitignore`, and the tarball is
larger than GitHub's 100 MB file limit.

```sh
cd release/$RUST_VERSION
# Export only your own key: a plain `gpg --armor --export` writes every key in the keyring
gpg --armor --export <your key id> > linic.asc
gh release create "$RUST_VERSION" --title "$RUST_VERSION" \
    rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz \
    rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.sha512.txt \
    rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.md5.txt \
    rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz.sig \
    rust-$RUST_VERSION-i586.build.log \
    rust-$RUST_VERSION-i586.bootstrap.toml \
    linic.asc
cd -
```

Without `gh`, create the release on github.com and upload the same seven files.
Then check the download script from an empty directory:

```sh
mkdir /tmp/release-check && cd /tmp/release-check && ~/path/to/rust-i586/tools/github-release-download.sh $RUST_VERSION
```

---

## If the TLS check before `x.py dist` fails

The Dockerfile checks index.crates.io, static.crates.io and static.rust-lang.org against Tiny Core's
CA bundle. If that step fails, see "If the TLS check fails" in `README.md`:

```sh
./tools/get-certificate.sh /tmp/certificates
./tools/show-cert-info.sh /tmp/certificates/index.crates.io.crt
```
