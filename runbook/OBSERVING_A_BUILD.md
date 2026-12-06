# Observing a Build

What the machine does during `make build`, how to watch it, and what limits each part. Written from the
1.95.0 and 1.96.0 builds on an AMD Phenom II X6 with 16 GB of RAM and a mechanical SATA disk.

---

## Three things that limit a build

| Limit | When it matters | What helps |
|---|---|---|
| Speed of one core | Serial stretches: only one task can run at that moment | A faster core; more cores don't help |
| Number of cores | Parallel stretches: many tasks at once (`x.py dist -j $CPU_CORES`) | More cores |
| The disk | Processes waiting for reads or writes | Keeping writes in RAM (`runbook/RAM_WRITEBACK.md`), a faster disk |

The total time is a mix of the three, and which one dominates changes from phase to phase.

**Serial** means steps that have to happen one after another, because each needs the result of the
previous one. While such a stretch runs, one core is busy and the others wait, however many cores the
machine has. **Parallel** work can be split across cores.

---

## Tools to watch with

The build runs in a container, but container processes are ordinary processes of the host's kernel:
`top` and `ps` on the host show them.

In `top`:

- `1` shows each core separately;
- `c` shows full command lines instead of program names;
- `V` shows the tree of processes: which process started which;
- in the `%Cpu(s)` line, `us` + `sy` is time spent working, `id` is time with nothing to do, and `wa` is
  time spent idle waiting for the disk;
- in the `S` (state) column, `R` is running, `S` is sleeping, and `D` is waiting for the disk.

From another terminal:

```sh
ps -eo pid,ppid,pcpu,etime,args --forest | less    # all processes as a tree, with CPU use
free -h                                            # memory: "used" vs "buff/cache"
```

To record CPU, disk and memory over the whole build, see "Measure" in `runbook/RAM_WRITEBACK.md`.

---

## Phase by phase

### 1. Builder image

`docker build -f Dockerfile.builder` downloads the Tiny Core packages with `tce-load`. It takes minutes
the first time and seconds afterwards, because Docker reuses the cached layers.

### 2. Cloning the sources (git)

`build-locally.sh` clones rust-lang/rust with `--depth 1` and runs
`git submodule update --init --recursive`. For 1.96.0 that's 12 submodules: llvm-project, gcc, cargo,
rustc-perf, enzyme, backtrace and six books. All are marked `shallow = true` in `.gitmodules`, so git
downloads only their latest version, not their history. llvm-project and gcc still have a very large number
of files.

One git command is a small team of processes. In `top` you see several `git` lines and a
`git-remote-http`. Roughly:

```
git submodule update            ← started by build-locally.sh, waits
└─ git submodule--helper …      ← walks through the submodules, waits
   └─ git clone … src/gcc       ← one submodule at a time
      ├─ git-remote-https …     ← downloads from GitHub over HTTPS
      └─ git index-pack --stdin ← decompresses and checks what arrives
```

- They all show up as `git` because they're the same program run with different arguments. Press `c` in
  `top` to tell them apart.
- `git-remote-http` is really `git-remote-https`: the kernel keeps only the first 15 characters of a
  process name. Both names point to the same program.
- Most of these processes sit idle, waiting for the one below them. While a download runs, the network
  helper and `index-pack` work as a pipeline, so two of them can use CPU at the same time.

This phase mostly keeps one core at 100%. That's git being limited by the speed of one core:

1. `index-pack` reads GitHub's stream of compressed objects in order, decompresses every object and
   computes its SHA-1 hash. That first pass uses one thread. The pass that rebuilds objects stored as
   differences can use threads, but by default at most 3.
2. Checkout writes the files with one worker by default.
3. `git submodule update` handles one submodule at a time by default.

There are also moments when git uses little CPU. It may be waiting for GitHub to prepare the data, or for
the disk while writing files (check `wa` and state `D`).

Two git options would spread the work over several cores. The scripts don't use them: the clone happens
once per version (a resumed build keeps it) and costs minutes against hours of compiling.

- `git submodule update --init --recursive --jobs 4` fetches several submodules at once.
- `git -c checkout.workers=0 …` writes files with one worker per core. On a hard disk this may help less,
  since parallel writes mean more seeking.

### 3. configure and the TLS check

Seconds. `./configure` writes `bootstrap.toml`, then `build-locally.sh` checks that index.crates.io,
static.crates.io and static.rust-lang.org can be reached with Tiny Core's CA bundle.

### 4. `x.py dist`

This phase is most of the build. Roughly in this order:

- **Downloading the bootstrap compiler** from static.rust-lang.org. It's limited by the network, and short.
- **Compiling LLVM** from source (`download-ci-llvm=false`). This is C++: many `cc1plus` processes at once,
  and all cores are busy for long periods. It's mostly limited by the number of cores.
- **Compiling the Rust compiler, its standard library, cargo, clippy and rustdoc.** `rustc` processes run
  up to `CPU_CORES` at once, but the compiler's crates depend on each other in long chains. Dozens of
  crates wait for a central one like `rustc_middle`, so the build alternates between parallel stretches
  and serial stretches where one `rustc` runs alone.
- **Packaging:** at the end the tarballs are assembled and compressed. Up to 1.98.0, `x.py dist` also
  built two source archives, `rustc-$V-src` and `rustc-$V-src-gpl`. For each, it linked the whole
  source tree into a staging directory, vendored every crate, and compressed the result. The `-gpl`
  one also includes `src/gcc`, which nothing else in the build reads, so its many files were read from
  the disk cold, one by one. That kept the disk 99% busy after the `Dist rustc-$V-src-gpl` line. The
  archives were not published, so the build now skips them (`dist.src-tarball=false`).

The build triple is `i686-unknown-linux-gnu` and Tiny Core's x86 user space is 32-bit, so every compiler
process is a 32-bit program. Each can address at most 4 GB, however much RAM the machine has.

### 5. Release files and image

`copy-artifacts.sh` and the image build take minutes. The image build downloads `compiletc` and
`openssl` with `tce-load` and installs about 470 MB of toolchain.

---

## Memory: why "used" stays low

During the 1.95.0 build, RAM used never went above about 3 GB of 16 GB. Two reasons:

- **The compile doesn't need more.** Memory in use is roughly the sum of the jobs running at that moment.
  `-j 6` allows at most 6, each typically a few hundred MB to a couple of GB. During serial stretches only
  one or two run.
- **"Used" doesn't count the page cache.** Linux uses all otherwise-free RAM as a cache for files; `free -h`
  shows it as `buff/cache`. During a build, most of the remaining RAM holds build files:
  - **Reads:** after the first read, a file comes from RAM instead of the disk.
  - **Writes:** they go to RAM first, marked "dirty", and are copied to disk in the background.

So for reads the machine already behaves as if it had a RAM disk. What remains is writes: everything the
build keeps eventually has to reach the disk. `runbook/RAM_WRITEBACK.md` keeps writes in RAM longer.

---

## This machine's CPU

The Phenom II X6 is fast enough for this build, but some work runs without hardware help:

- **Hashing:** it has no SHA instructions (AMD added them with Zen), so git's SHA-1 checks run in software.
  By default git also uses a slower SHA-1 that detects collision attacks.
- **Encryption:** it has no AES instructions (AMD added them with Bulldozer), so HTTPS decryption runs in
  software too.
- **32-bit code:** in the 32-bit user space, hashing and decompression code tends to run somewhat slower,
  because 32-bit x86 has fewer registers.

This matters most in the single-core stretches: the clone and the serial parts of the compile.

---

## What moving the build tree out of the image changed

| Build | Where the build tree was | Time |
|---|---|---|
| 1.95.0, `make build` | Inside the image, written through the container's filesystem | ~15 h, of which about 1 h 47 min was the layer export |
| 1.94.0, `make build-locally` | On the disk, no container | ~4 h 48 min |
| 1.96.0, `make build` | In a host directory mounted into the container with write-back settings | 3 h 45 min |
| 1.97.0, `make build` | In a host directory mounted into the container with write-back settings | 4 h 16 min |

All of these ran on a Phenom II X6 with a mechanical SATA disk. The difference between 1.95.0 and 1.96.0
is far larger than a version change would explain, and the removed layer export accounts for less than 2
hours of it. The rest most likely came from no longer writing the ~20 GB build tree through the
container's filesystem. 1.96.0 was even faster than the 1.94.0 local build; the write-back settings
from `runbook/RAM_WRITEBACK.md` were on for it and they may account for part of that.
