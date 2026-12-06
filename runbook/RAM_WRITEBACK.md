# RAM Write-back Runbook

Keep the build's writes in RAM for up to 10 minutes before they go to the hard disk, and measure
whether it helps. Use it around a build; the settings affect the whole machine until reboot.

---

## What it does

Linux first writes files to RAM ("dirty" pages) and copies them to disk in the background. Reads are
already served from RAM once a file is in the page cache; see "Memory: why used stays low" in
`runbook/OBSERVING_A_BUILD.md`. By default the kernel starts copying dirty pages to disk when either:

- the data is older than 30 s (`vm.dirty_expire_centisecs = 3000`), or
- dirty data exceeds 10% of available memory (`vm.dirty_background_ratio = 10`, about 1.5 GB here).

A build writes 1.5 GB quickly, so both limits have to be raised.

- **What it helps:** a temporary file that is deleted within the window never reaches the disk. Everything
  else is written in larger batches, which suits a hard disk better than many small scattered writes.
- **What it doesn't change:** files that stay in the build tree (most of the ~20 GB) are still written in
  the end, and waiting caused by reading files that aren't in the cache is not affected.
- **Risk, accepted:** a power cut loses up to 10 minutes of writes, from every program on the machine.

---

## 1. Write down the current values

```sh
sysctl vm.dirty_background_ratio vm.dirty_ratio vm.dirty_expire_centisecs | tee ~/writeback-defaults.txt
```

The usual defaults are 10, 20 and 3000.

---

## 2. Apply before the build

```sh
# background 30%: background writeback starts past ~4 GB of dirty data, or at 10 minutes of age
# ratio 50%: past ~7 GB, programs that write are paused until the disk catches up
# expire 60000: dirty data may wait up to 10 minutes (the unit is 1/100 s)
sudo sysctl vm.dirty_background_ratio=30 vm.dirty_ratio=50 vm.dirty_expire_centisecs=60000
```

Nothing to change in Docker: these are host kernel settings, and writes from containers follow them.

---

## 3. Check that it works

During the build:

```sh
watch -n 10 "grep -E '^(Dirty|Writeback):' /proc/meminfo"
```

`Dirty` should climb to several GB. With the defaults it stays under about 1.5 GB.

---

## 4. Measure

Start these with the build. They record one line per minute until stopped:

```sh
vmstat -t 60 > ~/vmstat-$RUST_VERSION.log &
iostat -x -t sdb 60 > ~/iostat-$RUST_VERSION.log &    # from the sysstat package
```

How to read them:

| Where | Column | Meaning |
|---|---|---|
| vmstat | `wa` | % of time the CPU sat idle waiting for the disk |
| vmstat | `id` | % of time the CPU had nothing to do, for example during a serial stretch |
| vmstat | `us` + `sy` | % of time the CPU was working |
| vmstat | `b` / `r` | processes blocked on I/O / ready to run |
| iostat | `%util` | near 100 means the disk is saturated |

In `top`, press `1` to see each core. One core at 100% and the others idle means only one task can run at
that moment: a serial stretch. During the compile, it's one crate that the others are waiting for; while
cloning, it's git's single-threaded work. No disk setting helps there; only a faster core would. A high `wa`
and processes in state `D` mean the build is waiting for the disk. `runbook/OBSERVING_A_BUILD.md` goes
through what each phase of the build looks like.

Stop the recording after the build:

```sh
kill %1 %2      # or: pkill vmstat; pkill iostat
```

Comparing total build times won't isolate the effect of these settings, because the build changed in
other ways too (no layer export since 1.96.0). Compare the `wa` share across builds instead.

To follow the logs:
```sh
while :; do head -n 2 ~/vmstat-$RUST_VERSION.log && tail -n 4 ~/vmstat-$RUST_VERSION.log && sleep 30; done
```

---

## 5. Undo after the build

Reboot, or set the values written down in step 1:

```sh
sudo sysctl vm.dirty_background_ratio=10 vm.dirty_ratio=20 vm.dirty_expire_centisecs=3000
```

To keep the settings permanently instead (not recommended, since they affect everything on the
machine), put them in `/etc/sysctl.d/90-writeback.conf`, one `name = value` line each, and run
`sudo sysctl --system`.

---

## Going further: RAM disks

Not used by the build, and not tested here. With the build tree in a host directory, 1.96.0 took
3 h 45 min, so check the `wa` numbers before trying this.

Three Linux features have similar names:

- **tmpfs** is a RAM disk: a filesystem that lives in the page cache, using RAM only for what is stored in
  it. It has no compression, so the ~20 GB build tree doesn't fit in 16 GB of RAM.
- **zram** is a block device stored compressed in RAM. With a filesystem on it, it is a compressed RAM
  disk. It can also be used as swap.
- **zswap** is a compressed cache in front of an existing swap device on disk. This machine has no swap,
  so it doesn't apply.

A compressed RAM disk for the build tree would look like this:

```sh
sudo modprobe zram
DEV=$(sudo zramctl --find --size 24G --algorithm lz4)      # 24G = capacity before compression
echo 11G | sudo tee /sys/block/$(basename $DEV)/mem_limit  # hard cap on RAM: writes fail past it
sudo mkfs.ext4 -q -m 0 -O ^has_journal $DEV                # no journal, no reserved blocks
sudo mkdir -p /mnt/rambuild
sudo mount -o noatime,discard $DEV /mnt/rambuild           # discard: deleted files free their RAM
sudo chown 1001:50 /mnt/rambuild                           # tc:staff; check with `id` in the builder image
zramctl                                                    # DATA = stored, COMPR = compressed, TOTAL = RAM used
```

Then:

- point Rust's build directory at it, with `./configure … --set build.build-dir=…` and a second `-v` mount
  on `docker run`;
- copy the release files to the disk before tearing it down: `sudo umount /mnt/rambuild` and
  `sudo zramctl --reset $DEV`.

Choices and costs:

- **`discard` is essential:** without it, deleted files keep using zram memory.
- **lz4, not zstd:** compression takes CPU away from compiling; zstd compresses better but costs more.
- **The compression ratio decides whether it fits, and it's unknown for this build tree.** At 3:1,
  ~20 GB takes about 7 GB of RAM; at 2:1, about 10 GB, which is tight next to the compilers and the OS.
  `mem_limit` makes a full zram fail the build instead of starving the machine.
- **Nothing in zram survives an unmount, a reboot or a power cut.** A crash means starting over: this
  gives up the resume ability of the host directory.

A variant is tmpfs plus zram used as swap. The kernel then compresses the least-used tmpfs pages into
zram, so a tmpfs larger than RAM works. When both fill up, though, the kernel's out-of-memory killer picks
a process to kill instead of reporting a clean "disk full". Even without RAM disks, a zram swap is worth
having on a machine with no swap; on Debian, `systemd-zram-generator` or `zram-tools` sets one up at boot.
