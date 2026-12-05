# RAM Write-back Runbook

Keep the build's writes in RAM for up to 10 minutes before they go to the hard disk, and measure
whether it helps. Use it around a build; the settings affect the whole machine until reboot.

---

## What it does

Linux first writes files to RAM ("dirty" pages) and copies them to disk in the background. By default
it starts copying when either:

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
| vmstat | `id` | % of time the CPU had nothing to do (a serial stretch of the build) |
| vmstat | `us` + `sy` | % of time the CPU was working |
| vmstat | `b` / `r` | processes blocked on I/O / ready to run |
| iostat | `%util` | near 100 means the disk is saturated |

In `top`, press `1` to see each core. One core at 100% and the others idle means a serial stretch: no disk
setting helps there. A high `wa` and processes in state `D` mean the build is waiting for the disk.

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

## If `wa` stays high

The next step is a compressed RAM disk (zram) for the build tree, with Rust's `build.build-dir` pointing
at it. It needs the build tree to fit compressed in RAM (unknown ratio, ~20 GB uncompressed), and a crash
then means starting over, since nothing in zram survives a reboot. Not set up in this repo yet.
