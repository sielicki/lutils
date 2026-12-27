<!-- SPDX-License-Identifier: Apache-2.0 -->
# Linux applets

These initial implementations read Linux kernel data. They require the relevant
procfs or sysfs mounts and access to the requested files. Unsupported options
return an error. The smoke checks in `tests/applets/check_linux.py` exercise a
subset of the supported behavior on the GitHub Linux runner.

## Kernel identity

- `arch` and `uname -m` use the native Lean target architecture. Running a binary under emulation may give a different answer from the host kernel.
- `uname` supports combined `-asnrvm` flags and their long forms. The all-fields output assumes GNU/Linux.
- `hostname` displays the kernel hostname. `-s` and `-d` split that name at the first dot without DNS lookups.
- `sysctl [-n] KEY...` reads dotted or slash-separated keys in `/proc/sys`. It does not write settings.

## CPUs

- `nproc` counts the process affinity set. `--all` counts present CPUs and `--ignore=N` subtracts from either count. It does not inspect cgroup quotas or OpenMP settings.
- `lscpu` shows selected CPU fields or lists online CPUs with `--parse=CPU`.
- `chcpu --list` is a read-only status extension. `chcpu -e CPU` or `--enable CPU` takes
  a single present CPU number and requests that Linux bring it online. This
  changes system state and requires permission to write the sysfs control.
  Use `--sysroot DIR` before the operation to select a trusted alternate root.
  CI exercises writes only in a temporary fixture. Disabling CPUs is unsupported.

## Memory

- `free` displays memory and swap in KiB by default. It also supports bytes, MiB and GiB.
- `vmstat` shows runnable and blocked tasks and memory counters. `-s` includes cumulative kernel VM statistics. Sampling intervals and rates are omitted.
- `hugetop` prints one snapshot of huge page counters.
- `slabtop` ranks caches by object bytes in slabinfo 2.1. `--file FILE` reads a saved snapshot where the live file requires privileges.

## Processes

- `ps` lists all visible processes with PID, parent, numeric UID, state, resident memory and command name. It accepts a comma-separated PID selection and two headerless output formats (`-o pid=` and `-o comm=`).
- `top` prints a single snapshot sorted by resident memory.
- `pwdx` resolves working directories for numeric PIDs.
- `pmap` displays the kernel's raw memory map for each numeric PID or `self`. The kernel may restrict access.
- `lsns` lists namespace types for the caller or one PID. It does not group processes by namespace inode.
- `pgrep` matches kernel command names with the project's single-branch extended regex subset. It accepts separate `-x`, `-l`, and `-c` flags.
- `pidof [-s]` matches exact kernel names. Names can be truncated by the kernel.
- `pidwait` polls by exact name or `-F PIDFILE` until the initial matches exit. It checks start times to distinguish PID reuse. It treats a task disappearing from procfs as an exit.

## Filesystem and IPC tables

- `mount` lists the caller’s mounts, optionally restricted to one filesystem type with `-t`. Changing mounts is unsupported.
- `mountpoint [-q] PATH` resolves symlinks and looks for the path in mountinfo. Ordinary paths return status 32.
- `lslocks [-p PID]` displays held locks from procfs with device and inode. It skips waiters.
- `lsipc` shows the kernel’s System V IPC tables. Use `-m`, `-q` or `-s` for shared memory, message queues or semaphores.

## System load

- `uptime` reports elapsed time and load averages. `-p` omits load and `--raw` prints whole seconds. Calendar boot time is unsupported.
- `tload` renders a snapshot of one-, five- and fifteen-minute averages. Bars show whole units, capped at 70 columns.
- `w` lists foreground processes on controlling terminals with numeric user, terminal and session IDs. It uses procfs and omits login history.

## Command and log output

- `watch` executes a command directly without a shell. It prints successive snapshots to stdout. Use `-t` to suppress titles, `-n` for the interval (minimum 100 ms), and `--count N` to stop after N runs and return the last command’s exit code.
- `dmesg -F FILE` displays a saved syslog-format kernel log, stripping leading priority tags unless `-r` is given. Reading the live ring buffer is unsupported.

## Device tables

- `lsblk` lists device names, major/minor numbers and KiB counts from the partitions table. `-b` converts those KiB counts to bytes. The output is flat. Device selections use kernel names or `/dev/NAME`.
- `fdisk -l` reports Linux disk sector counts. With files or devices it reads only the first sector and lists nonempty MBR entries, with decimal partition types. GPT decoding, extended partitions and all writes are unsupported.
- `lsmem` shows unmerged physical memory block ranges in decimal bytes and their states from sysfs. `-o RANGE` selects just the intervals.
