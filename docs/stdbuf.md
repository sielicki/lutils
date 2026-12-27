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

## Linux startup hook

The parent validates modes in Lean and launches the command directly.
After exec, only the child can configure its own C standard streams.
On Linux the loader runs `lib/lutils-stdbuf.so` from the directory of the
resolved `stdbuf` executable through `LD_PRELOAD`. Keep these two files
together when copying the command. A missing hook, an installation path
containing whitespace or a colon, or an unsupported platform results in
a setup error. Lookup never searches the working directory or `PATH`.

The [Lean decoder](../Lutils/Stdbuf/Hook.lean) uses unboxed scalars. The
[stdio adapter](../native/stdbuf.cpp) supplies the environment bytes,
allocates stream buffers and calls `setvbuf`. The hook has no dependency
on GNU coreutils or the Lean runtime. The package test checks its dynamic
dependencies and reads a child's output before normal exit flushing.

The helper applies to dynamically linked programs using C standard streams.
Static executables, commands that manage their own buffering or use raw
file descriptors, and processes that ignore preloading can bypass these
settings. The applet waits for a child process, so the command has a
different process ID from the launcher.
