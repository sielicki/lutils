<!-- SPDX-License-Identifier: Apache-2.0 -->
# lutils

Lean 4 implementations of Unix utilities. Each command has its own
executable and a fixed entry point.

## Build on Linux

Install Bazelisk as `bazel`, system C and C++ compilers and Linux development headers.
Bazel downloads the pinned Lean SDK and source dependencies. To build only
`cat` and the modules it imports, run

```sh
bazel build //:cat
bazel-bin/bin/cat README.md
```

Use `bazel build //:applets` for the full set in `bazel-bin/bin/`. The
targets for `[` and `[[` are `//:bracket` and `//:double_bracket`.
Build the `rpm` command with `//:rpm_cli`. The `//:rpm` target builds the Linux package.
Renaming a binary leaves its behavior unchanged.
Build and run all commands with ordinary user permissions.

The [Starlark index](bazel/index.bzl) discovers Lean imports and applet names.
The [Bazel rules](bazel/lean.bzl) invoke `lean` and `leanc` directly.
They share module outputs across targets and link each executable separately.
The [module definition](MODULE.bazel) pins the Linux and macOS SDKs and Lean source
archives. Lean implements archive formats, compression, pattern matching,
Unicode width tables and Linux ACL encoding. Bazel's C++ toolchain compiles
system bindings as position-independent objects in C++26 mode with a C++23
fallback. Remote execution is unsupported.

For another target, run `bazel build //:c_sources` and use its compilers
and Lean runtime. See the [cross-compilation instructions](docs/portability.md)
for the archive layout and the status of each platform.

`nix develop` supplies GNU coreutils, uutils coreutils, Python, and Perl for
comparison and conformance testing. The [nixpkgs hook tests](tests/README.md#nixpkgs-hook-comparisons)
compare lutils with GNU tools on temporary source trees. Run them with
`nix develop --command bazel test //:nixpkgs_hooks_test`.

On Linux the standalone executable links prefer `ld.mold` or `mold` on
`PATH` and fall back to the SDK linker. Use
`--repo_env=LUTILS_LINKER=sdk` for the SDK alone or
`--repo_env=LUTILS_LINKER=mold` to require mold. Only final executable
links depend on the selected linker. Each mold process runs with one
thread so Bazel can schedule multiple links in parallel.

### Lean tooling and LLVM

Build `//:lean_ide` for import files and editor indexes in `bazel-bin/lib`
without linking applets. To inspect one module, run

```sh
bazel build //:Lutils.Cat.Main --output_groups=lean_imports,lean_ide
bazel run //bazel:lean -- --version
```

Linux users can select the LLVM 19 backend for Lean 4.37.1 explicitly.
The first command builds the native compiler once and reuses the release
standard library. Keep the `result` symlink as a Nix garbage collection root.

```sh
nix build .#lean-llvm
export LEAN_LLVM_SDK="$(realpath result)"
bazel build --config=llvm //:cat
printf 'hello\n' | bazel-bin/bin/cat
```

The default toolchain uses Lean's C backend. The LLVM configuration requires
the matching immutable Nix SDK. It uses `lean -b` for modules and entry points,
then `leanc` compiles each bitcode file to an object shared by dependent links.
Lean also emits the portable C export in the same frontend pass. Both backends
produce `.ilean` indexes without adding them to downstream compilation inputs.

## Build on macOS

On Apple Silicon or Intel, install the Xcode command line tools and Bazelisk,
then use the same command targets as on Linux. Run `bazel build //:applets`
and `sh tests/portable.sh` to check the [portable operations](tests/portable.sh)
against local tools. [Darwin CI](.github/workflows/darwin.yml) also checks
that every command has its own executable. Some operations still require
Linux facilities such as procfs, Linux ioctls and POSIX ACL extended attributes.

## Linux packages

[GitHub Releases](https://github.com/sielicki/lutils/releases) includes
x86-64 and Arm64 Linux archives with static applets, plus Debian, RPM and
pacman packages. Each passing push to `main` triggers a stable release for
each new first-parent commit, starting at `v0.1.1`. See the
[release guide](docs/releases.md) for checksums and platform requirements,
and the [distribution recipes](packaging/README.md) for Arch, Gentoo,
Guix, openSUSE, OBS and COPR.

For a static build use `bazel build --config=static //:applets //:linux_tar`.
The archive is `bazel-bin/linux_tar.tar.zst`. The separate stdbuf hook
works with dynamically linked glibc programs.

Use [rules_pkg](https://github.com/bazelbuild/rules_pkg) through the
[package targets](bazel/packages.bzl) on Linux x86-64 or Arm64.
The RPM target requires `rpmbuild` on `PATH` when Bazel resolves toolchains.
On Ubuntu, the `rpm` package provides it. Install `zstd` for the Debian
package and Linux archive. The `.deb` requires a zstd-capable `dpkg`.

```sh
bazel build //:deb
bazel build //:rpm
bazel build //:packages
```

The last command builds both packages under `bazel-bin/`. Each installs
the same standalone executables in `/usr/libexec/lutils` with mode `0755`.
The packages place the [stdio hook](docs/stdbuf.md) for `stdbuf` in
`/usr/libexec/lutils/lib/`.
Use an explicit path such as `/usr/libexec/lutils/grep` to try a command.
Installation leaves `/usr/bin` and the system `PATH` unchanged.

Run `bazel test //:packages_test --test_output=all` with `dpkg-deb`, `rpm`,
`rpm2cpio` and `cpio` available. The test checks metadata and compares every
extracted command with its build output in a temporary directory.
The [Linux packages workflow](.github/workflows/packages.yml) saves tested,
unsigned development packages for seven days on manual runs.

## License

lutils is licensed under the [Apache License, Version 2.0](LICENSE).
Third-party dependencies and upstream test fixtures retain their own licenses.

## Contributing

Use [Conventional Commits](CONTRIBUTING.md). GitHub Actions checks the
incoming commits and previews the release notes generated by git-cliff.

## Source layout

Each implemented utility has a folder at `Lutils/UTILITY/Main.lean`. The
`Lutils/Shared` modules hold code used across utilities, such as path handling,
copy and remove operations, and the `head`/`tail` engine. Each utility module
registers its command name and runner through an `AppletTag` type. Keep imports
on separate lines and declare one `abbrev NAMEApplet := AppletTag "name" runName`
per command. The Bazel index reads those declarations and the module headers.
Commands listed under multiple projects share one folder.
`[` uses `Lutils/Bracket`.
For OS functions missing from Lean IO, [the native modules](native/)
provide bindings to the host C library and Linux services.

For example, [basenc](Lutils/Basenc/Main.lean) shares its
[option parser](Lutils/Shared/BaseCommand.lean) and
[codecs](Lutils/Shared/BaseEncoding.lean) with `base32` and `base64`.
The [alphabet tests](tests/command_cases/basenc.py) use bytes that encode
as `+///` in Base64 and `-___` in Base64URL.

## Supported operations

Many implemented commands support a subset of options or a single mode.
The following guides describe their current scope.

- [TFTP transfers, protocol limits and verification](docs/tftp.md)
- [BusyBox command modes, input handling and limitations](docs/busybox.md)
- [Text, formatting, comparisons and expressions](tests/applets/text.md)
- [Files, archives and command execution](docs/files.md)
- [Linux system information and process listings](docs/linux.md)
- [POSIX operations, permissions, sessions and terminal controls](docs/posix.md)
- [Stream buffering and the Linux startup hook](docs/stdbuf.md)

Run as an ordinary user. Never install these executables setuid or setgid.
`login` and `su` support the current account only and do not authenticate.
Some Linux commands provide read-only views or snapshots. For example,
`mount` lists mounts and `top` prints a single snapshot.

## Utility status

This table tracks Coreutils, GNU Grep, nine other
[uutils projects](https://uutils.org/#projects) and BusyBox. Each row
represents a command in one project. Shared names use the same lutils
executable and test results across projects.

The [BusyBox 1.38.0 source](https://github.com/vda-linux/busybox_mirror/tree/1_38_0)
registers 440 distinct names across build configurations. The list includes
optional aliases, the `busybox` dispatcher and the `unit` test runner.
“No” means lutils has no standalone command by that name. BusyBox-specific
comparisons use the BusyBox build in the pinned Nix shell. Its enabled
applets can differ from the full source inventory. The coverage column
describes individual checks, and full option parity remains unverified.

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
| Coreutils | `cat` | Yes | GNU/uutils corpus; NetBSD fixtures; Behavior cases |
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
| BusyBox | `[` | Yes | Basic case |
| BusyBox | `[[` | Yes | Behavior cases |
| BusyBox | `acpid` | No | — |
| BusyBox | `add-shell` | No | — |
| BusyBox | `addgroup` | No | — |
| BusyBox | `adduser` | No | — |
| BusyBox | `adjtimex` | Yes | Behavior cases |
| BusyBox | `ar` | Yes | Behavior cases |
| BusyBox | `arch` | Yes | Basic case |
| BusyBox | `arp` | No | — |
| BusyBox | `arping` | No | — |
| BusyBox | `ascii` | Yes | Behavior cases |
| BusyBox | `ash` | No | — |
| BusyBox | `awk` | Yes | Behavior cases |
| BusyBox | `base32` | Yes | GNU/uutils corpus |
| BusyBox | `base64` | Yes | GNU/uutils corpus |
| BusyBox | `basename` | Yes | GNU suite; uutils cases; GNU/uutils corpus; NetBSD cases |
| BusyBox | `bash` | No | — |
| BusyBox | `bbconfig` | No | — |
| BusyBox | `bc` | Yes | Behavior cases |
| BusyBox | `beep` | No | — |
| BusyBox | `blkdiscard` | No | — |
| BusyBox | `blkid` | Yes | Behavior cases |
| BusyBox | `blockdev` | Yes | Basic case |
| BusyBox | `bootchartd` | No | — |
| BusyBox | `brctl` | No | — |
| BusyBox | `bunzip2` | Yes | Behavior cases |
| BusyBox | `busybox` | No | — |
| BusyBox | `bzcat` | Yes | Behavior cases |
| BusyBox | `bzip2` | Yes | Behavior cases |
| BusyBox | `cal` | Yes | Behavior cases |
| BusyBox | `cat` | Yes | GNU/uutils corpus; NetBSD fixtures; Behavior cases |
| BusyBox | `chat` | No | — |
| BusyBox | `chattr` | No | — |
| BusyBox | `chcon` | No | — |
| BusyBox | `chgrp` | Yes | Basic case |
| BusyBox | `chmod` | Yes | GNU/uutils corpus |
| BusyBox | `chown` | Yes | Basic case |
| BusyBox | `chpasswd` | No | — |
| BusyBox | `chpst` | Yes | Behavior cases |
| BusyBox | `chroot` | Yes | Basic case |
| BusyBox | `chrt` | Yes | Behavior cases |
| BusyBox | `chvt` | No | — |
| BusyBox | `cksum` | Yes | GNU/uutils corpus |
| BusyBox | `clear` | Yes | Behavior cases |
| BusyBox | `cmp` | Yes | GNU corpus; Behavior cases |
| BusyBox | `comm` | Yes | GNU/uutils corpus |
| BusyBox | `conspy` | No | — |
| BusyBox | `cp` | Yes | GNU/uutils corpus |
| BusyBox | `cpio` | Yes | Behavior cases |
| BusyBox | `crc32` | Yes | Behavior cases |
| BusyBox | `crond` | No | — |
| BusyBox | `crontab` | No | — |
| BusyBox | `cryptpw` | No | — |
| BusyBox | `cttyhack` | No | — |
| BusyBox | `cut` | Yes | GNU/uutils corpus |
| BusyBox | `date` | Yes | GNU/uutils corpus |
| BusyBox | `dc` | Yes | Behavior cases |
| BusyBox | `dd` | Yes | Basic case |
| BusyBox | `deallocvt` | No | — |
| BusyBox | `delgroup` | No | — |
| BusyBox | `deluser` | No | — |
| BusyBox | `depmod` | No | — |
| BusyBox | `devfsd` | No | — |
| BusyBox | `devmem` | No | — |
| BusyBox | `df` | Yes | Basic case |
| BusyBox | `dhcprelay` | No | — |
| BusyBox | `diff` | Yes | GNU corpus; Behavior cases |
| BusyBox | `dirname` | Yes | GNU suite; uutils cases; GNU/uutils corpus; NetBSD cases |
| BusyBox | `dmesg` | Yes | Basic case |
| BusyBox | `dnsd` | No | — |
| BusyBox | `dnsdomainname` | Yes | Behavior cases |
| BusyBox | `dos2unix` | Yes | Behavior cases |
| BusyBox | `dpkg` | No | — |
| BusyBox | `dpkg-deb` | Yes | Behavior cases |
| BusyBox | `du` | Yes | Basic case |
| BusyBox | `dumpkmap` | No | — |
| BusyBox | `dumpleases` | Yes | Behavior cases |
| BusyBox | `echo` | Yes | uutils cases; GNU/uutils corpus |
| BusyBox | `ed` | Yes | Behavior cases |
| BusyBox | `egrep` | Yes | Behavior cases |
| BusyBox | `eject` | No | — |
| BusyBox | `env` | Yes | Basic case |
| BusyBox | `envdir` | Yes | Behavior cases |
| BusyBox | `envuidgid` | Yes | Behavior cases |
| BusyBox | `ether-wake` | No | — |
| BusyBox | `expand` | Yes | GNU/uutils corpus |
| BusyBox | `expr` | Yes | Basic case |
| BusyBox | `factor` | Yes | Basic case |
| BusyBox | `fakeidentd` | No | — |
| BusyBox | `fallocate` | Yes | Behavior cases |
| BusyBox | `false` | Yes | GNU/uutils corpus |
| BusyBox | `fatattr` | No | — |
| BusyBox | `fbset` | No | — |
| BusyBox | `fbsplash` | No | — |
| BusyBox | `fdflush` | No | — |
| BusyBox | `fdformat` | No | — |
| BusyBox | `fdisk` | Yes | Basic case |
| BusyBox | `fgconsole` | Yes | Behavior cases |
| BusyBox | `fgrep` | Yes | Behavior cases |
| BusyBox | `find` | Yes | GNU corpus; Behavior cases |
| BusyBox | `findfs` | Yes | Behavior cases |
| BusyBox | `flash_eraseall` | No | — |
| BusyBox | `flash_lock` | No | — |
| BusyBox | `flash_unlock` | No | — |
| BusyBox | `flashcp` | No | — |
| BusyBox | `flock` | Yes | Behavior cases |
| BusyBox | `fold` | Yes | Basic case |
| BusyBox | `free` | Yes | Basic case |
| BusyBox | `freeramdisk` | No | — |
| BusyBox | `fsck` | No | — |
| BusyBox | `fsck.minix` | No | — |
| BusyBox | `fsfreeze` | Yes | Basic case |
| BusyBox | `fstrim` | No | — |
| BusyBox | `fsync` | Yes | Behavior cases |
| BusyBox | `ftpd` | No | — |
| BusyBox | `ftpget` | No | — |
| BusyBox | `ftpput` | No | — |
| BusyBox | `fuser` | Yes | Behavior cases |
| BusyBox | `getenforce` | Yes | Behavior cases |
| BusyBox | `getfattr` | Yes | Behavior cases |
| BusyBox | `getopt` | Yes | Behavior cases |
| BusyBox | `getsebool` | Yes | Behavior cases |
| BusyBox | `getty` | No | — |
| BusyBox | `grep` | Yes | GNU corpus |
| BusyBox | `groups` | Yes | Basic case |
| BusyBox | `gunzip` | Yes | Behavior cases |
| BusyBox | `gzip` | Yes | Behavior cases |
| BusyBox | `halt` | No | — |
| BusyBox | `hd` | Yes | Behavior cases |
| BusyBox | `hdparm` | No | — |
| BusyBox | `head` | Yes | GNU suite; GNU/uutils corpus; FreeBSD cases |
| BusyBox | `hexdump` | Yes | Behavior cases |
| BusyBox | `hexedit` | No | — |
| BusyBox | `hostid` | Yes | Basic case |
| BusyBox | `hostname` | Yes | Behavior cases |
| BusyBox | `httpd` | No | — |
| BusyBox | `hush` | No | — |
| BusyBox | `hwclock` | Yes | Behavior cases |
| BusyBox | `i2cdetect` | No | — |
| BusyBox | `i2cdump` | No | — |
| BusyBox | `i2cget` | No | — |
| BusyBox | `i2cset` | No | — |
| BusyBox | `i2ctransfer` | No | — |
| BusyBox | `id` | Yes | Basic case |
| BusyBox | `ifconfig` | No | — |
| BusyBox | `ifdown` | No | — |
| BusyBox | `ifenslave` | No | — |
| BusyBox | `ifplugd` | No | — |
| BusyBox | `ifup` | No | — |
| BusyBox | `inetd` | No | — |
| BusyBox | `init` | No | — |
| BusyBox | `inotifyd` | No | — |
| BusyBox | `insmod` | No | — |
| BusyBox | `install` | Yes | GNU/uutils corpus |
| BusyBox | `ionice` | Yes | Behavior cases |
| BusyBox | `iostat` | Yes | Behavior cases |
| BusyBox | `ip` | No | — |
| BusyBox | `ipaddr` | No | — |
| BusyBox | `ipcalc` | Yes | Behavior cases |
| BusyBox | `ipcrm` | No | — |
| BusyBox | `ipcs` | Yes | Behavior cases |
| BusyBox | `iplink` | No | — |
| BusyBox | `ipneigh` | No | — |
| BusyBox | `iproute` | No | — |
| BusyBox | `iprule` | No | — |
| BusyBox | `iptunnel` | No | — |
| BusyBox | `kbd_mode` | Yes | Behavior cases |
| BusyBox | `kill` | Yes | Basic case |
| BusyBox | `killall` | Yes | Behavior cases |
| BusyBox | `killall5` | No | — |
| BusyBox | `klogd` | No | — |
| BusyBox | `last` | Yes | Basic case |
| BusyBox | `less` | Yes | Behavior cases |
| BusyBox | `link` | Yes | GNU/uutils corpus |
| BusyBox | `linux32` | Yes | Behavior cases |
| BusyBox | `linux64` | Yes | Behavior cases |
| BusyBox | `linuxrc` | No | — |
| BusyBox | `ln` | Yes | GNU/uutils corpus |
| BusyBox | `load_policy` | No | — |
| BusyBox | `loadfont` | No | — |
| BusyBox | `loadkmap` | No | — |
| BusyBox | `logger` | Yes | Behavior cases |
| BusyBox | `login` | Yes | Basic case |
| BusyBox | `logname` | Yes | Basic case |
| BusyBox | `logread` | No | — |
| BusyBox | `losetup` | Yes | Behavior cases |
| BusyBox | `lpd` | No | — |
| BusyBox | `lpq` | No | — |
| BusyBox | `lpr` | No | — |
| BusyBox | `ls` | Yes | GNU/uutils corpus |
| BusyBox | `lsattr` | Yes | Behavior cases |
| BusyBox | `lsblk` | Yes | Basic case |
| BusyBox | `lsmod` | Yes | Behavior cases |
| BusyBox | `lsof` | Yes | Behavior cases |
| BusyBox | `lspci` | Yes | Behavior cases |
| BusyBox | `lsscsi` | Yes | Behavior cases |
| BusyBox | `lsusb` | Yes | Behavior cases |
| BusyBox | `lzcat` | Yes | Behavior cases |
| BusyBox | `lzma` | Yes | Behavior cases |
| BusyBox | `lzop` | Yes | Behavior cases |
| BusyBox | `lzopcat` | No | — |
| BusyBox | `makedevs` | No | — |
| BusyBox | `makemime` | No | — |
| BusyBox | `man` | Yes | Behavior cases |
| BusyBox | `matchpathcon` | No | — |
| BusyBox | `md5sum` | Yes | GNU/uutils corpus |
| BusyBox | `mdev` | No | — |
| BusyBox | `mesg` | Yes | Basic case |
| BusyBox | `microcom` | No | — |
| BusyBox | `mim` | Yes | Behavior cases |
| BusyBox | `minips` | Yes | Behavior cases |
| BusyBox | `mkdir` | Yes | GNU/uutils corpus |
| BusyBox | `mkdosfs` | No | — |
| BusyBox | `mke2fs` | No | — |
| BusyBox | `mkfifo` | Yes | Basic case |
| BusyBox | `mkfs.ext2` | No | — |
| BusyBox | `mkfs.minix` | No | — |
| BusyBox | `mkfs.reiser` | No | — |
| BusyBox | `mkfs.vfat` | No | — |
| BusyBox | `mknod` | Yes | Basic case |
| BusyBox | `mkpasswd` | No | — |
| BusyBox | `mkswap` | No | — |
| BusyBox | `mktemp` | Yes | Basic case |
| BusyBox | `modinfo` | Yes | Behavior cases |
| BusyBox | `modprobe` | No | — |
| BusyBox | `more` | Yes | Basic case |
| BusyBox | `mount` | Yes | Basic case |
| BusyBox | `mountpoint` | Yes | Behavior cases |
| BusyBox | `mpstat` | Yes | Behavior cases |
| BusyBox | `mt` | No | — |
| BusyBox | `mv` | Yes | GNU/uutils corpus |
| BusyBox | `nameif` | No | — |
| BusyBox | `nanddump` | No | — |
| BusyBox | `nandwrite` | No | — |
| BusyBox | `nbd-client` | No | — |
| BusyBox | `nc` | No | — |
| BusyBox | `netcat` | No | — |
| BusyBox | `netstat` | No | — |
| BusyBox | `nice` | Yes | Basic case |
| BusyBox | `nl` | Yes | Basic case |
| BusyBox | `nmeter` | No | — |
| BusyBox | `nohup` | Yes | Basic case |
| BusyBox | `nologin` | Yes | Basic case |
| BusyBox | `nproc` | Yes | Basic case |
| BusyBox | `nsenter` | No | — |
| BusyBox | `nslookup` | No | — |
| BusyBox | `ntpd` | No | — |
| BusyBox | `nuke` | No | — |
| BusyBox | `od` | Yes | Basic case |
| BusyBox | `openvt` | No | — |
| BusyBox | `partprobe` | No | — |
| BusyBox | `passwd` | No | — |
| BusyBox | `paste` | Yes | GNU/uutils corpus |
| BusyBox | `patch` | Yes | Behavior cases |
| BusyBox | `pgrep` | Yes | Basic case |
| BusyBox | `pidof` | Yes | Basic case |
| BusyBox | `ping` | No | — |
| BusyBox | `ping6` | No | — |
| BusyBox | `pipe_progress` | Yes | Behavior cases |
| BusyBox | `pivot_root` | No | — |
| BusyBox | `pkill` | Yes | Basic case |
| BusyBox | `pmap` | Yes | Basic case |
| BusyBox | `popmaildir` | No | — |
| BusyBox | `poweroff` | No | — |
| BusyBox | `powertop` | No | — |
| BusyBox | `printenv` | Yes | GNU/uutils corpus |
| BusyBox | `printf` | Yes | GNU/uutils corpus |
| BusyBox | `ps` | Yes | Basic case |
| BusyBox | `pscan` | No | — |
| BusyBox | `pstree` | Yes | Behavior cases |
| BusyBox | `pwd` | Yes | GNU/uutils corpus |
| BusyBox | `pwdx` | Yes | Basic case |
| BusyBox | `raidautorun` | No | — |
| BusyBox | `rdate` | No | — |
| BusyBox | `rdev` | Yes | Behavior cases |
| BusyBox | `readahead` | Yes | Behavior cases |
| BusyBox | `readlink` | Yes | Basic case |
| BusyBox | `readprofile` | No | — |
| BusyBox | `realpath` | Yes | GNU/uutils corpus |
| BusyBox | `reboot` | No | — |
| BusyBox | `reformime` | Yes | Behavior cases |
| BusyBox | `remove-shell` | No | — |
| BusyBox | `renice` | Yes | Basic case |
| BusyBox | `reset` | Yes | Behavior cases |
| BusyBox | `resize` | No | — |
| BusyBox | `restorecon` | No | — |
| BusyBox | `resume` | No | — |
| BusyBox | `rev` | Yes | Behavior cases |
| BusyBox | `rfkill` | Yes | Behavior cases |
| BusyBox | `rm` | Yes | GNU/uutils corpus |
| BusyBox | `rmdir` | Yes | GNU/uutils corpus |
| BusyBox | `rmmod` | No | — |
| BusyBox | `route` | No | — |
| BusyBox | `rpm` | Yes | Behavior cases |
| BusyBox | `rpm2cpio` | Yes | Behavior cases |
| BusyBox | `rtcwake` | No | — |
| BusyBox | `run-init` | No | — |
| BusyBox | `run-parts` | Yes | Behavior cases |
| BusyBox | `runcon` | No | — |
| BusyBox | `runlevel` | Yes | Behavior cases |
| BusyBox | `runsv` | No | — |
| BusyBox | `runsvdir` | No | — |
| BusyBox | `rx` | No | — |
| BusyBox | `script` | No | — |
| BusyBox | `scriptreplay` | Yes | Behavior cases |
| BusyBox | `sed` | Yes | GNU corpus; Behavior cases |
| BusyBox | `seedrng` | No | — |
| BusyBox | `selinuxenabled` | Yes | Behavior cases |
| BusyBox | `sendmail` | No | — |
| BusyBox | `seq` | Yes | GNU suite; uutils cases; GNU/uutils corpus; FreeBSD case |
| BusyBox | `sestatus` | Yes | Behavior cases |
| BusyBox | `setarch` | Yes | Behavior cases |
| BusyBox | `setconsole` | No | — |
| BusyBox | `setenforce` | No | — |
| BusyBox | `setfattr` | Yes | Behavior cases |
| BusyBox | `setfiles` | No | — |
| BusyBox | `setfont` | No | — |
| BusyBox | `setkeycodes` | No | — |
| BusyBox | `setlogcons` | No | — |
| BusyBox | `setpriv` | No | — |
| BusyBox | `setsebool` | No | — |
| BusyBox | `setserial` | No | — |
| BusyBox | `setsid` | Yes | Basic case |
| BusyBox | `setuidgid` | No | — |
| BusyBox | `sh` | No | — |
| BusyBox | `sha1sum` | Yes | GNU/uutils corpus |
| BusyBox | `sha256sum` | Yes | GNU/uutils corpus |
| BusyBox | `sha384sum` | Yes | GNU/uutils corpus |
| BusyBox | `sha3sum` | Yes | Behavior cases |
| BusyBox | `sha512sum` | Yes | GNU/uutils corpus |
| BusyBox | `showkey` | No | — |
| BusyBox | `shred` | Yes | Basic case |
| BusyBox | `shuf` | Yes | Basic case |
| BusyBox | `slattach` | No | — |
| BusyBox | `sleep` | Yes | GNU/uutils corpus; Behavior cases |
| BusyBox | `smemcap` | No | — |
| BusyBox | `softlimit` | Yes | Behavior cases |
| BusyBox | `sort` | Yes | GNU/uutils corpus |
| BusyBox | `split` | Yes | Basic case |
| BusyBox | `ssl_client` | No | — |
| BusyBox | `ssl_server` | No | — |
| BusyBox | `start-stop-daemon` | No | — |
| BusyBox | `stat` | Yes | GNU/uutils corpus |
| BusyBox | `strings` | Yes | Behavior cases |
| BusyBox | `stty` | Yes | Basic case |
| BusyBox | `su` | Yes | Basic case |
| BusyBox | `sulogin` | No | — |
| BusyBox | `sum` | Yes | GNU/uutils corpus |
| BusyBox | `sv` | No | — |
| BusyBox | `svc` | No | — |
| BusyBox | `svlogd` | No | — |
| BusyBox | `svok` | Yes | Behavior cases |
| BusyBox | `swapoff` | No | — |
| BusyBox | `swapon` | Yes | Behavior cases |
| BusyBox | `switch_root` | No | — |
| BusyBox | `sync` | Yes | Basic case |
| BusyBox | `sysctl` | Yes | Behavior cases |
| BusyBox | `syslogd` | No | — |
| BusyBox | `tac` | Yes | GNU/uutils corpus |
| BusyBox | `tail` | Yes | GNU/uutils corpus; FreeBSD cases |
| BusyBox | `tar` | Yes | Behavior cases |
| BusyBox | `taskset` | Yes | Behavior cases |
| BusyBox | `tc` | No | — |
| BusyBox | `tcpsvd` | No | — |
| BusyBox | `tee` | Yes | GNU/uutils corpus |
| BusyBox | `telnet` | No | — |
| BusyBox | `telnetd` | No | — |
| BusyBox | `test` | Yes | Basic case |
| BusyBox | `tftp` | Yes | Behavior cases |
| BusyBox | `tftpd` | Yes | Behavior cases |
| BusyBox | `time` | Yes | Behavior cases |
| BusyBox | `timeout` | Yes | Behavior cases |
| BusyBox | `top` | Yes | Basic case |
| BusyBox | `touch` | Yes | GNU/uutils corpus |
| BusyBox | `tr` | Yes | GNU/uutils corpus |
| BusyBox | `traceroute` | No | — |
| BusyBox | `traceroute6` | No | — |
| BusyBox | `tree` | Yes | Behavior cases |
| BusyBox | `true` | Yes | GNU/uutils corpus |
| BusyBox | `truncate` | Yes | Basic case |
| BusyBox | `ts` | Yes | Behavior cases |
| BusyBox | `tsort` | Yes | Basic case |
| BusyBox | `tty` | Yes | Basic case |
| BusyBox | `ttysize` | Yes | Behavior cases |
| BusyBox | `tunctl` | No | — |
| BusyBox | `tune2fs` | No | — |
| BusyBox | `ubiattach` | No | — |
| BusyBox | `ubidetach` | No | — |
| BusyBox | `ubimkvol` | No | — |
| BusyBox | `ubirename` | No | — |
| BusyBox | `ubirmvol` | No | — |
| BusyBox | `ubirsvol` | No | — |
| BusyBox | `ubiupdatevol` | No | — |
| BusyBox | `udhcpc` | No | — |
| BusyBox | `udhcpc6` | No | — |
| BusyBox | `udhcpd` | No | — |
| BusyBox | `udpsvd` | No | — |
| BusyBox | `uevent` | No | — |
| BusyBox | `umount` | Yes | Basic case |
| BusyBox | `uname` | Yes | Basic case |
| BusyBox | `uncompress` | Yes | Behavior cases |
| BusyBox | `unexpand` | Yes | GNU/uutils corpus |
| BusyBox | `uniq` | Yes | GNU/uutils corpus |
| BusyBox | `unit` | No | — |
| BusyBox | `unix2dos` | Yes | Behavior cases |
| BusyBox | `unlink` | Yes | GNU/uutils corpus |
| BusyBox | `unlzma` | Yes | Behavior cases |
| BusyBox | `unlzop` | No | — |
| BusyBox | `unshare` | No | — |
| BusyBox | `unxz` | Yes | Behavior cases |
| BusyBox | `unzip` | Yes | Behavior cases |
| BusyBox | `uptime` | Yes | Basic case |
| BusyBox | `users` | Yes | Basic case |
| BusyBox | `usleep` | Yes | Behavior cases |
| BusyBox | `uudecode` | Yes | Behavior cases |
| BusyBox | `uuencode` | Yes | Behavior cases |
| BusyBox | `uuidgen` | Yes | Basic case |
| BusyBox | `vconfig` | No | — |
| BusyBox | `vi` | No | — |
| BusyBox | `vlock` | No | — |
| BusyBox | `vmstat` | Yes | Basic case |
| BusyBox | `volname` | Yes | Behavior cases |
| BusyBox | `w` | Yes | Basic case |
| BusyBox | `wall` | No | — |
| BusyBox | `watch` | Yes | Basic case |
| BusyBox | `watchdog` | No | — |
| BusyBox | `wc` | Yes | GNU/uutils corpus |
| BusyBox | `wget` | No | — |
| BusyBox | `which` | Yes | Behavior cases |
| BusyBox | `who` | Yes | Basic case |
| BusyBox | `whoami` | Yes | Basic case |
| BusyBox | `whois` | Yes | Behavior cases |
| BusyBox | `xargs` | Yes | GNU corpus; Behavior cases |
| BusyBox | `xxd` | Yes | Behavior cases |
| BusyBox | `xz` | Yes | Behavior cases |
| BusyBox | `xzcat` | Yes | Behavior cases |
| BusyBox | `yes` | Yes | GNU/uutils corpus |
| BusyBox | `zcat` | Yes | Behavior cases |
| BusyBox | `zcip` | No | — |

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
