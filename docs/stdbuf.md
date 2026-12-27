<!-- SPDX-License-Identifier: Apache-2.0 -->
# stdbuf

`bazel-bin/bin/stdbuf -oL COMMAND [ARG]...` asks the command's C library to flush
standard output after each line. Use `-o0` to disable output buffering.

- Choose a stream with `-i` or `--input`, `-o` or `--output`, and `-e` or
  `--error`. At least one stream option is required. Options stop at the
  command name or `--`.
- Modes are `0`, a decimal buffer size in bytes, or `L` for output streams.
  Size suffixes include `K`, `KiB`, `kB`, `M`, `MiB`, `MB` and larger units
  through terabytes. Requesting a particular size depends on the C library.
- The applet returns the child's exit status. Setup errors return 125,
  launch failures 126, and a missing command 127.

## Linux dependency

The applet starts the command directly. It loads the system
[coreutils buffering library](https://github.com/coreutils/coreutils/blob/master/src/libstdbuf.c)
in the child with `LD_PRELOAD`. The helper must be installed under a known
system coreutils directory, such as
[`/usr/libexec/coreutils` on Ubuntu](https://packages.ubuntu.com/noble/amd64/coreutils/filelist).
The lookup never searches the working directory or `PATH`. Missing helpers
and unsupported platforms produce a setup error.

The helper applies to dynamically linked programs using C standard streams.
Static executables, commands that manage their own buffering or use raw
file descriptors, and processes that ignore preloading can bypass these
settings. The applet waits for a child process, so the command has a
different process ID from the launcher.
