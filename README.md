<!-- SPDX-License-Identifier: Apache-2.0 -->
# lutils

Lean 4 implementations of 168 Unix utilities. Each command has its own
executable and a fixed entry point.

## Build on Linux

Install Bazelisk as `bazel`, a system C compiler and Linux development headers.
Bazel downloads the pinned Lean SDK and source dependencies. To build only
`cat` and the modules it imports, run

```sh
bazel build //:cat
bazel-bin/bin/cat README.md
```

Use `bazel build //:applets` for the full set in `bazel-bin/bin/`. The
target for `[` is `//:bracket`. Renaming a binary leaves its behavior unchanged.
Build and run all commands with ordinary user permissions.

The [Starlark index](bazel/index.bzl) discovers Lean imports and applet names.
The [Bazel rules](bazel/lean.bzl) invoke `lean` and `leanc` directly.
They share module outputs across targets and link each executable separately.
The [module definition](MODULE.bazel) pins the Linux and macOS SDKs and Lean source
archives. The native helpers use the host C compiler. Remote execution is
unsupported.

For another target, run `bazel build //:c_sources` and use its C compiler
and Lean runtime. See the [cross-compilation instructions](docs/portability.md)
for the archive layout and the status of each platform.

`nix develop` supplies GNU coreutils, uutils coreutils, Python, and Perl for
comparison and conformance testing. The [nixpkgs hook tests](tests/README.md#nixpkgs-hook-comparisons)
compare lutils with GNU tools on temporary source trees. Run them with
`nix develop --command bazel test //:nixpkgs_hooks_test`.

## Build on macOS

On Apple Silicon or Intel, install the Xcode command line tools and Bazelisk,
then use the same command targets as on Linux. Run `bazel build //:applets`
and `sh tests/portable.sh` to check the [portable operations](tests/portable.sh)
against local tools. [Darwin CI](.github/workflows/darwin.yml) also checks
that every command has its own executable. Some operations still require
Linux facilities such as procfs, Linux ioctls and libacl.

## Linux packages

Use [rules_pkg](https://github.com/bazelbuild/rules_pkg) through the
[package targets](bazel/packages.bzl) on Linux x86-64 or Arm64.
The RPM target requires `rpmbuild` on `PATH` when Bazel resolves toolchains.
On Ubuntu, the `rpm` package provides it.

```sh
bazel build //:deb
bazel build //:rpm
bazel build //:packages
```

The last command builds both packages under `bazel-bin/`. Each installs
the same standalone executables in `/usr/libexec/lutils` with mode `0755`.
Use an explicit path such as `/usr/libexec/lutils/grep` to try a command.
Installation leaves `/usr/bin` and the system `PATH` unchanged.

Run `bazel test //:packages_test --test_output=all` with `dpkg-deb`, `rpm`,
`rpm2cpio` and `cpio` available. The test checks metadata and compares every
extracted command with its build output in a temporary directory.
The [Linux packages workflow](.github/workflows/packages.yml) saves tested,
unsigned packages for seven days on manual runs and packaging changes to
`main`. These are development builds.

## License

lutils is licensed under the [Apache License, Version 2.0](LICENSE).
Third-party dependencies and upstream test fixtures retain their own licenses.

## Source layout

Each utility has a folder at `Lutils/UTILITY/Main.lean`. The
`Lutils/Shared` modules hold code used across utilities, such as path handling,
copy and remove operations, and the `head`/`tail` engine. Each utility module
registers its command name and runner through an `AppletTag` type. Keep imports
on separate lines and declare one `abbrev NAMEApplet := AppletTag "name" runName`
per command. The Bazel index reads those declarations and the module headers.
Commands listed under multiple projects share one folder.
`[` uses `Lutils/Bracket`.
For OS functions missing from Lean IO, [native/posix.c](native/posix.c)
provides bindings to the host C library and Linux services.

For example, [basenc](Lutils/Basenc/Main.lean) shares its
[option parser](Lutils/Shared/BaseCommand.lean) and
[codecs](Lutils/Shared/BaseEncoding.lean) with `base32` and `base64`.
The [alphabet tests](tests/command_cases/basenc.py) use bytes that encode
as `+///` in Base64 and `-___` in Base64URL.

## Supported operations

All tracked commands have an implementation. Many support a subset of
options or a single mode. The following guides describe the initial scope.

- [Text, formatting, comparisons and expressions](tests/applets/text.md)
- [Files, archives and command execution](docs/files.md)
- [Linux system information and process listings](docs/linux.md)
- [POSIX operations, permissions, sessions and terminal controls](docs/posix.md)
- [Stream buffering and its Linux library dependency](docs/stdbuf.md)

Run as an ordinary user. Never install these executables setuid or setgid.
`login` and `su` support the current account only and do not authenticate.
Some Linux commands provide read-only views or snapshots. For example,
`mount` lists mounts and `top` prints a single snapshot.

## Utility status

This single table tracks the current Coreutils applet list, GNU Grep, and
commands from the nine other [uutils projects](https://uutils.org/#projects)
targeted for `lutils`: Findutils, Diffutils, Util-linux, Procps, Sed, Tar,
Acl, Hostname, and Login. Each row is one utility in one project. A command can appear in
multiple projects. For the larger suites, this is a working list of current
implementations and published project examples, rather than every command the
original suite has ever provided.

“Yes” means the applet has working command-specific behavior. For example,
`tar` can create archives, list members and extract nested source trees.
See the [file utility notes](docs/files.md) for archive and compression limits.
The coverage column describes the reference corpus.
A basic case may exercise only argument validation. The
[reference report](tests/STATUS.md) records observed results including failures.
[Focused applet checks](tests/applets) run separately on pull requests.

| Project | Utility | Implemented in `lutils`? | Conformance coverage |
| --- | --- | --- | --- |
| Coreutils | `[` | Yes | Basic case |
| Coreutils | `arch` | Yes | Basic case |
| Coreutils | `b2sum` | Yes | GNU/uutils corpus |
| Coreutils | `base32` | Yes | GNU/uutils corpus |
| Coreutils | `base64` | Yes | GNU/uutils corpus |
| Coreutils | `basename` | Yes | GNU suite; uutils cases; GNU/uutils corpus; NetBSD cases |
| Coreutils | `basenc` | Yes | GNU/uutils corpus |
| Coreutils | `cat` | Yes | GNU/uutils corpus; NetBSD fixtures |
| Coreutils | `chgrp` | Yes | Basic case |
| Coreutils | `chmod` | Yes | GNU/uutils corpus |
| Coreutils | `chown` | Yes | Basic case |
| Coreutils | `chroot` | Yes | Basic case |
| Coreutils | `cksum` | Yes | GNU/uutils corpus |
| Coreutils | `comm` | Yes | GNU/uutils corpus |
| Coreutils | `cp` | Yes | GNU/uutils corpus |
| Coreutils | `csplit` | Yes | Basic case |
| Coreutils | `cut` | Yes | GNU/uutils corpus |
| Coreutils | `date` | Yes | GNU/uutils corpus |
| Coreutils | `dd` | Yes | Basic case |
| Coreutils | `df` | Yes | Basic case |
| Coreutils | `dir` | Yes | Basic case |
| Coreutils | `dircolors` | Yes | Basic case |
| Coreutils | `dirname` | Yes | GNU suite; uutils cases; GNU/uutils corpus; NetBSD cases |
| Coreutils | `du` | Yes | Basic case |
| Coreutils | `echo` | Yes | uutils cases; GNU/uutils corpus |
| Coreutils | `env` | Yes | Basic case |
| Coreutils | `expand` | Yes | GNU/uutils corpus |
| Coreutils | `expr` | Yes | Basic case |
| Coreutils | `factor` | Yes | Basic case |
| Coreutils | `false` | Yes | GNU/uutils corpus |
| Coreutils | `fmt` | Yes | Basic case |
| Coreutils | `fold` | Yes | Basic case |
| Coreutils | `groups` | Yes | Basic case |
| Coreutils | `head` | Yes | GNU suite; GNU/uutils corpus; FreeBSD cases |
| Coreutils | `hostid` | Yes | Basic case |
| Coreutils | `hostname` | Yes | Behavior cases |
| Coreutils | `id` | Yes | Basic case |
| Coreutils | `install` | Yes | GNU/uutils corpus |
| Coreutils | `join` | Yes | Basic case |
| Coreutils | `kill` | Yes | Basic case |
| Coreutils | `link` | Yes | GNU/uutils corpus |
| Coreutils | `ln` | Yes | GNU/uutils corpus |
| Coreutils | `logname` | Yes | Basic case |
| Coreutils | `ls` | Yes | GNU/uutils corpus |
| Coreutils | `md5sum` | Yes | GNU/uutils corpus |
| Coreutils | `mkdir` | Yes | GNU/uutils corpus |
| Coreutils | `mkfifo` | Yes | Basic case |
| Coreutils | `mknod` | Yes | Basic case |
| Coreutils | `mktemp` | Yes | Basic case |
| Coreutils | `more` | Yes | Basic case |
| Coreutils | `mv` | Yes | GNU/uutils corpus |
| Coreutils | `nice` | Yes | Basic case |
| Coreutils | `nl` | Yes | Basic case |
| Coreutils | `nohup` | Yes | Basic case |
| Coreutils | `nproc` | Yes | Basic case |
| Coreutils | `numfmt` | Yes | Basic case |
| Coreutils | `od` | Yes | Basic case |
| Coreutils | `paste` | Yes | GNU/uutils corpus |
| Coreutils | `pathchk` | Yes | Basic case |
| Coreutils | `pinky` | Yes | Basic case |
| Coreutils | `pr` | Yes | Basic case |
| Coreutils | `printenv` | Yes | GNU/uutils corpus |
| Coreutils | `printf` | Yes | GNU/uutils corpus |
| Coreutils | `ptx` | Yes | Basic case |
| Coreutils | `pwd` | Yes | GNU/uutils corpus |
| Coreutils | `readlink` | Yes | Basic case |
| Coreutils | `realpath` | Yes | GNU/uutils corpus |
| Coreutils | `rm` | Yes | GNU/uutils corpus |
| Coreutils | `rmdir` | Yes | GNU/uutils corpus |
| Coreutils | `seq` | Yes | GNU suite; uutils cases; GNU/uutils corpus; FreeBSD case |
| Coreutils | `sha1sum` | Yes | GNU/uutils corpus |
| Coreutils | `sha224sum` | Yes | GNU/uutils corpus |
| Coreutils | `sha256sum` | Yes | GNU/uutils corpus |
| Coreutils | `sha384sum` | Yes | GNU/uutils corpus |
| Coreutils | `sha512sum` | Yes | GNU/uutils corpus |
| Coreutils | `shred` | Yes | Basic case |
| Coreutils | `shuf` | Yes | Basic case |
| Coreutils | `sleep` | Yes | GNU/uutils corpus; Behavior cases |
| Coreutils | `sort` | Yes | GNU/uutils corpus |
| Coreutils | `split` | Yes | Basic case |
| Coreutils | `stat` | Yes | GNU/uutils corpus |
| Coreutils | `stdbuf` | Yes | Basic case |
| Coreutils | `stty` | Yes | Basic case |
| Coreutils | `sum` | Yes | GNU/uutils corpus |
| Coreutils | `sync` | Yes | Basic case |
| Coreutils | `tac` | Yes | GNU/uutils corpus |
| Coreutils | `tail` | Yes | GNU/uutils corpus; FreeBSD cases |
| Coreutils | `tee` | Yes | GNU/uutils corpus |
| Coreutils | `test` | Yes | Basic case |
| Coreutils | `timeout` | Yes | Behavior cases |
| Coreutils | `touch` | Yes | GNU/uutils corpus |
| Coreutils | `tr` | Yes | GNU/uutils corpus |
| Coreutils | `true` | Yes | GNU/uutils corpus |
| Coreutils | `truncate` | Yes | Basic case |
| Coreutils | `tsort` | Yes | Basic case |
| Coreutils | `tty` | Yes | Basic case |
| Coreutils | `uname` | Yes | Basic case |
| Coreutils | `unexpand` | Yes | GNU/uutils corpus |
| Coreutils | `uniq` | Yes | GNU/uutils corpus |
| Coreutils | `unlink` | Yes | GNU/uutils corpus |
| Coreutils | `uptime` | Yes | Basic case |
| Coreutils | `users` | Yes | Basic case |
| Coreutils | `vdir` | Yes | Basic case |
| Coreutils | `wc` | Yes | GNU/uutils corpus |
| Coreutils | `who` | Yes | Basic case |
| Coreutils | `whoami` | Yes | Basic case |
| Coreutils | `yes` | Yes | GNU/uutils corpus |
| Findutils | `find` | Yes | GNU corpus; Behavior cases |
| Findutils | `locate` | Yes | Basic case |
| Findutils | `updatedb` | Yes | Basic case |
| Findutils | `xargs` | Yes | GNU corpus; Behavior cases |
| Diffutils | `cmp` | Yes | GNU corpus; Behavior cases |
| Diffutils | `diff` | Yes | GNU corpus; Behavior cases |
| Diffutils | `diff3` | Yes | Behavior cases |
| Diffutils | `sdiff` | Yes | Behavior cases |
| Util-linux | `blockdev` | Yes | Basic case |
| Util-linux | `cal` | Yes | Behavior cases |
| Util-linux | `chcpu` | Yes | Basic case |
| Util-linux | `ctrlaltdel` | Yes | Basic case |
| Util-linux | `dmesg` | Yes | Basic case |
| Util-linux | `fdisk` | Yes | Basic case |
| Util-linux | `fsfreeze` | Yes | Basic case |
| Util-linux | `hexdump` | Yes | Behavior cases |
| Util-linux | `kill` | Yes | Basic case |
| Util-linux | `last` | Yes | Basic case |
| Util-linux | `lsblk` | Yes | Basic case |
| Util-linux | `lscpu` | Yes | Basic case |
| Util-linux | `lsipc` | Yes | Basic case |
| Util-linux | `lslocks` | Yes | Basic case |
| Util-linux | `lsmem` | Yes | Basic case |
| Util-linux | `lsns` | Yes | Basic case |
| Util-linux | `mcookie` | Yes | Basic case |
| Util-linux | `mesg` | Yes | Basic case |
| Util-linux | `mount` | Yes | Basic case |
| Util-linux | `mountpoint` | Yes | Behavior cases |
| Util-linux | `nologin` | Yes | Basic case |
| Util-linux | `renice` | Yes | Basic case |
| Util-linux | `rev` | Yes | Behavior cases |
| Util-linux | `setpgid` | Yes | Basic case |
| Util-linux | `setsid` | Yes | Basic case |
| Util-linux | `umount` | Yes | Basic case |
| Util-linux | `uuidgen` | Yes | Basic case |
| Procps | `free` | Yes | Basic case |
| Procps | `hugetop` | Yes | Basic case |
| Procps | `kill` | Yes | Basic case |
| Procps | `pgrep` | Yes | Basic case |
| Procps | `pidof` | Yes | Basic case |
| Procps | `pidwait` | Yes | Basic case |
| Procps | `pkill` | Yes | Basic case |
| Procps | `pmap` | Yes | Basic case |
| Procps | `ps` | Yes | Basic case |
| Procps | `pwdx` | Yes | Basic case |
| Procps | `skill` | Yes | Basic case |
| Procps | `slabtop` | Yes | Basic case |
| Procps | `snice` | Yes | Basic case |
| Procps | `sysctl` | Yes | Behavior cases |
| Procps | `tload` | Yes | Basic case |
| Procps | `top` | Yes | Basic case |
| Procps | `uptime` | Yes | Basic case |
| Procps | `vmstat` | Yes | Basic case |
| Procps | `w` | Yes | Basic case |
| Procps | `watch` | Yes | Basic case |
| Sed | `sed` | Yes | GNU corpus; Behavior cases |
| Tar | `tar` | Yes | Behavior cases |
| Acl | `chacl` | Yes | Basic case |
| Acl | `getfacl` | Yes | Behavior cases |
| Acl | `setfacl` | Yes | Behavior cases |
| Hostname | `hostname` | Yes | Behavior cases |
| Login | `login` | Yes | Basic case |
| Login | `newgrp` | Yes | Basic case |
| Login | `su` | Yes | Basic case |
| Grep | `grep` | Yes | GNU corpus |

`grep` currently supports streaming fixed-string search and a byte-oriented
BRE/ERE subset (anchors, dot, brackets, repetition, and top-level alternation),
plus recursive traversal (`-r`, `-R`), filename globs (`--include`, `--exclude`,
`--exclude-dir`) and NUL-delimited filenames (`-Z`).

`grep -P` uses a separate byte-oriented matcher written in Lean. Its single
pattern supports ordered alternatives, capturing and noncapturing groups,
one-digit backreferences, literal lookaround, ASCII classes and greedy
`?`, `*` and `+`. Counted and lazy repetition, inline modes and Unicode
properties are unsupported. The matcher rejects patterns over 4096 bytes
or 32 nested groups and reports an error if it exhausts its backtracking
budget. The BRE/ERE engine still omits grouping and backreferences.

Run `nix develop --command python3 tests/conformance.py` for the expanded
corpus, or `nix develop --command uv run tests/performance.py` for benchmarks. See
[tests/README.md](tests/README.md) for their provenance and runner options.
