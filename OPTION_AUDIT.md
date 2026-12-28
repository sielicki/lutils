<!-- SPDX-License-Identifier: Apache-2.0 -->
# Upstream feature review

[All findings](tests/source-findings.tsv) · [Probe results](tests/source-probes.json) · [System probe](tests/source_probe.py) · [BusyBox probe](tests/source_busybox_probe.py) · [Linux run](https://github.com/sielicki/lutils/actions/runs/52224898924/job/161499139887)

The review covered all 410 “Yes” rows in the [README at 3b8886e](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/README.md). It found **715 source findings across 268 of 276 command names**, including 52 that depend on the BusyBox build. The most urgent problems return success with lost data or a false match.

**[79 of 83 targeted comparisons](https://github.com/sielicki/lutils/actions/runs/52224898924/job/161499139887) differed** across 47 of 49 commands on [merged main at 191847a](https://github.com/sielicki/lutils/commit/191847aae310f5e2daec6955fed74f36ae22df27). Lutils exited zero in 35 of those cases, including 29 where the reference also exited zero. The examples were chosen because the source suggested problems. These counts cannot measure overall compatibility. No package substitution or system rebuild was attempted.

| Reference on Linux | Probes | Different | Different with lutils exit 0 |
| --- | ---: | ---: | ---: |
| GNU tools | 50 | 48 | 19 |
| BusyBox | 29 | 28 | 15 |
| util-linux | 3 | 3 | 1 |
| procps-ng | 1 | 0 | 0 |

## Common unsupported flags and operations

| Area | Observed on the runner |
| --- | --- |
| Staging files | GNU accepted `cp --parents`, `install -o`, `install -g`, `mktemp --suffix=.log` and `mktemp -q`. Lutils rejected each option. |
| Finding files | Lutils rejected `find -xdev`, `-mtime 0` and `-mmin -3`. GNU selected the newly created file in each case. |
| Shell scripts | The external `test` and `[` executables returned status 2 for `-r data` on a readable file. GNU returned 0. Shell builtins can hide this difference. |
| Process control | Lutils read `timeout -s TERM` and `timeout --foreground` as invalid durations and returned 125. It treated `setsid -w` as a program to execute. |
| Reports | Lutils rejected `id -G`, `ls -lh`, `df -h`, `lsblk -o TYPE` and `printf '%8.3s'`. |
| Streams | Lutils rejected `dd status=progress`, `tail -f` with piped input, `shuf -i 7-7` and `shuf -r`. The pipe case checks option acceptance and EOF handling. |
| Environment | With `TZ=EST5`, `date -d @0 +%z` printed `+0000` in place of `-0500`. With `OMP_THREAD_LIMIT=1`, `nproc` returned 4 on a runner where GNU returned 1. With `DU_BLOCK_SIZE=1`, `du` reported 4 in place of 4096. |
| Combined flags | `tar -tvf` omitted the metadata. `hexdump -b -x` omitted the hexadecimal words. Both commands returned success. |

Other source findings affect the main purpose of a utility. The reviewed `mount` lists mounts but rejects a source and target, `dmesg` needs a saved log, and `more` streams the whole input without an interactive pager. These three were reviewed in source only.

## GNU differences to fix first

| Fix first | Example | GNU result | lutils result |
| --- | --- | --- | --- |
| Reset the bit accumulator at valid padding | Decode two concatenated `MTIzNA==` records | `12341234`, eight bytes | Nine bytes, first four correct |
| Share the fix with Base32 | Decode two lines of `IFBA====` | `ABAB` | Five bytes |
| Keep file comparisons byte-exact | `diff -q a b` on bytes `61 ff 0a` and `61 fe 0a` | Different, exit 1 | Equal, exit 0 |
| Preserve verification errors | `sha256sum -c --ignore-missing` with one good file and a directory | Reports a read failure, exit 1 | Prints only the good file and exits 0 |
| Respect the output operand | `uniq data -` | Writes stdout | Creates a file named `-` |
| Preserve archive metadata | Archive two names linked to one file | Second member is a hard link | Two independent regular files |
| Preserve whole-line keys | `join -t ''` on `x one` and `x two` | No match | Prints `x one two` |
| Track ranges after a deletion | `sed -n -e 1d -e 1,3p` on four numbered lines | Prints 2 and 3 | Prints nothing |
| Respect character classes | `grep '[[:digit:]]'` on `x7` | Prints the line | Exits 1 |
| Continue the match search | `grep -ow cat` on `scatter cat` | Prints `cat` | Empty output, exit 0 |
| Respect checksum accumulator width | `sum -s` over 16,843,010 bytes of 0xff | Checksum 254 | Checksum 255 |
| Preserve unselected input | `numfmt --to=iec` on `1024 2048` | One line, `1.0K 2048` | Two lines, `1.0K` and `2.0K` |

The [raw observations](tests/source-probes.json) include the remaining examples, such as `cp --parents`, `dd status=progress`, `tar --exclude` during creation, `expr` precedence and NUL-delimited non-UTF-8 arguments to `xargs`.

**Two version distinctions matter.** Both `cut` probes matched the runner’s GNU 9.4. The more recent [GNU parser](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/cut.c#L1400) supports a multibyte delimiter and [avoids splitting characters](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/cut.c#L1502) with `-b -n`. The unpadded final Base64 record is also version-sensitive. GNU 9.4 writes eight correct bytes and exits 1. The newer upstream test expects success. The fully padded pair reproduces the corruption independently.


<details>
<summary>Source locations for the examples</summary>

  - `base32 --decode` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/tests/basenc/basenc.pl#L368) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Shared/BaseEncoding.lean#L459)
  - `base64 --decode` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/tests/basenc/base64.pl#L127) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Shared/BaseEncoding.lean#L459)
  - `diff -q` — [upstream](https://ftp.gnu.org/gnu/diffutils/diffutils-3.12.tar.xz) `diffutils/src/analyze.c:503` and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Diff/Main.lean#L170)
  - `sha256sum --check --ignore-missing` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/cksum.c#L1222) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Shared/Checksum.lean#L176)
  - `uniq INPUT -` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/uniq.c#L370) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Uniq/Main.lean#L268)
  - `tar -c hard links` — [upstream](https://ftp.gnu.org/gnu/tar/tar-1.35.tar.xz) `tar/src/create.c:1495` and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Tar/Create.lean#L120)
  - `join -t ''` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/join.c#L1125) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Join/Main.lean#L20)
  - `sed -n -e 1d -e 1,3p` — [upstream](https://ftp.gnu.org/gnu/sed/sed-4.9.tar.xz) `sed/sed/execute.c:843` and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Sed/Main.lean#L128)
  - `grep [[:digit:]]` — [upstream](https://ftp.gnu.org/gnu/grep/grep-3.12.tar.xz) `grep/lib/dfa.c:1029` and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Grep/Regex.lean#L67)
  - `grep -ow` — [upstream](https://ftp.gnu.org/gnu/grep/grep-3.12.tar.xz) `grep/src/dfasearch.c:548` and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Grep/Main.lean#L185)
  - `sum -s, --sysv` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/sum.c#L170) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Shared/LegacySum.lean#L71)
  - `numfmt standard input fields` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/numfmt.c#L1461) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Numfmt/Main.lean#L207)
  - `cut -b LIST -n` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/cut.c#L1502) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Cut/Main.lean#L336)
  - `cut -d CHAR` — [upstream](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/cut.c#L1400) and [lutils](https://github.com/sielicki/lutils/blob/3b8886e9f6f54b2eceb4457db06d488fa2403ddc/Lutils/Cut/Main.lean#L351)

</details>

## Where BusyBox and GNU disagree

The [BusyBox 1.37.0 comparison](https://github.com/sielicki/lutils/actions/runs/52224607705/job/161498248584) used the project’s Nix build with `LC_ALL=C`. Of 29 selected probes, 28 differed across 18 utilities. These differences need a choice of reference before changing shared behavior.

| Invocation | BusyBox 1.37.0 | lutils | GNU source |
| --- | --- | --- | --- |
| `install -m u+x data copy` | Starts from 0755 and produces 0755 | Starts from zero and produces 0100. The non-root runner could not read the new file. | [Starts from zero](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/install.c#L1097) |
| `tee -` | Sends the input to stdout twice | Writes it once to stdout and once to a file named `-` | [Opens the named file](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/tee.c#L259) |
| `sort -c left right` | Reports disorder when `b,c` is followed by `a,b` | Passes because each file is sorted separately | [Rejects multiple input files in check mode](https://github.com/coreutils/coreutils/blob/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d/src/sort.c#L5136) |

Other useful cases include `awk -f one -f two`, which loses the first script in lutils, and `fold -w 30`, which replaces all three high bytes of `63 61 66 c3 a9 ff 0a` with question marks. BusyBox preserved them. The runner accepted `gzip -1`, `gzip -n`, `unzip -d DIR` and `unzip ARCHIVE -x NAME`. Lutils rejected all four.

The one match was `xxd -p -c 0` with 35 bytes of input. Both wrapped after 30 bytes. The [BusyBox source snapshot](https://git.busybox.net/busybox/tree/util-linux/hexdump_xxd.c?id=9a522fa7e410551a7099b8a94a124b5b681d0148#n284) suppresses that wrap when zero is explicit.

## Evidence and reproduction

The TSV references the [source snapshot at 3b8886e](https://github.com/sielicki/lutils/tree/3b8886e9f6f54b2eceb4457db06d488fa2403ddc). The README inventory was unchanged through the ten cleanup merges. The [expanded audit commit](https://github.com/sielicki/lutils/commit/7f4cc30e83025248e26b7c5fd2e6f9585f6e32de) added probes and temporary calls from the test harnesses to [191847a](https://github.com/sielicki/lutils/commit/191847aae310f5e2daec6955fed74f36ae22df27). All 55 observations from the [first GNU run](https://github.com/sielicki/lutils/actions/runs/52221722361/job/161488982904) and [BusyBox run](https://github.com/sielicki/lutils/actions/runs/52224607705/job/161498248584) repeated on the measured fields. The [expanded run](https://github.com/sielicki/lutils/actions/runs/52224898924/job/161499139887) added 28 cases. Its success means the comparisons finished.

The 83 probes exercise 80 individual source findings. They use fresh temporary directories on Ubuntu 24.04. The two scripts record exit code, stdout, selected filesystem effects and stderr, in that order. Equality compares status, a stdout prefix of up to 120 bytes and the recorded effects. Stderr is diagnostic only, capped at 110 bytes. With `pgrep -a` and a pattern that matches no process, both programs returned 1 with empty stdout. Only stderr revealed that lutils rejected the arguments. The two `cut` cases and one `xxd` case also matched on measured fields.

To reproduce on a Linux CI runner after building `//:applets`, run `python3 tests/source_probe.py` from the repository root and `python3 tests/source_busybox_probe.py` in the project’s Nix test environment with `LUTILS_BUSYBOX_BIN` set. The temporary calls were removed after the run. The programs print one `AUDIT` JSON record per case.

- The first script uses `/usr/bin`, `LC_ALL=C.UTF-8` and `TZ=UTC` with per-probe environment overrides in the JSON. It checks literal `-` output files, tar member names and hard-link flags, and installation owner, group and size. Generated temporary names are normalized, with file existence, prefix and suffix checked separately.
- The second uses the pinned BusyBox and `LC_ALL=C`. It checks selected output paths, permissions and up to 60 bytes per file. The first attempt stopped on an unreadable output. The completed runs record that condition alongside the mode.
- The runner reported `base64 (GNU coreutils) 9.4`, `diff (GNU diffutils) 3.10`, `/usr/bin/sed (GNU sed) 4.9`, `grep (GNU grep) 3.11`, `tar (GNU tar) 1.35`, `xargs (GNU findutils) 4.9.0`, `lsblk from util-linux 2.39.3`, `pgrep from procps-ng 4.0.4`, `BusyBox v1.37.0 () multi-call binary.`. The source snapshots below may differ.

## Coverage

| README project | Yes rows | Rows with a finding | Missing | Partial | Ignored | Build-dependent |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Coreutils | 107 | 105 | 85 | 89 | 15 | 0 |
| Findutils | 4 | 4 | 4 | 10 | 0 | 0 |
| Diffutils | 4 | 4 | 2 | 6 | 0 | 0 |
| Util-linux | 27 | 27 | 19 | 30 | 2 | 0 |
| Procps | 20 | 20 | 15 | 23 | 1 | 0 |
| Sed | 1 | 1 | 2 | 4 | 0 | 0 |
| Tar | 1 | 1 | 0 | 5 | 2 | 0 |
| Acl | 3 | 3 | 3 | 3 | 0 | 0 |
| Hostname | 1 | 1 | 0 | 2 | 0 | 0 |
| Login | 3 | 3 | 2 | 3 | 1 | 0 |
| Grep | 1 | 1 | 0 | 6 | 0 | 0 |
| BusyBox | 238 | 226 | 152 | 170 | 7 | 52 |
| Total | 410 | 396 | 284 | 351 | 28 | 52 |

**How to read the counts.** This is a targeted review of likely gaps. It samples one or two examples per command in most cases, with extra attention to more complex utilities. A finding describes a command, reference project and feature. Shared code can cause the same issue in several commands. For example, the SHA utilities use the same manifest reader. The totals do not estimate a compatibility percentage.

- **Missing** means the operation or syntax is unavailable.
- **Partial** means the implementation handles a narrower case or behaves differently.
- **Ignored** means an accepted option, environment setting or input detail has no effect where upstream uses it.
- **Optional** identifies behavior that depends on the BusyBox configuration. Verify the target build before prioritizing it.

In the table export, `changed` and `match` describe the Linux probes. `source` marks examples based only on inspection. `status` records reviewed rows without a finding.

Fourteen project rows had no finding in this pass. Of the 276 command names, eight have no finding under any reviewed reference — `ascii`, `clear`, `false`, `fsync`, `getenforce`, `getsebool`, `runlevel` and `true`. Generic help and version handling were excluded. Passing any one check leaves other flags, combinations, input sizes and platform behavior open.

## Next regression tests

1. Compare bytes and exit status for padded encoding records, invalid UTF-8 in `diff` and `xargs`, and malformed or unreadable checksum entries. Include both file and pipe input and split the data at record boundaries.
2. Check filesystem results after commands exit. Record files named `-`, compare hard-link identities after archive extraction and check whether directory copies preserve parents.
3. Use exact records for text comparisons. Include whole-line joins, default `numfmt` field selection, POSIX bracket classes, a skipped start address in `sed`, and a match occurring after a rejected word boundary.
4. Test omitted options alongside explicit ones. In particular, contrast `watch` and `watch -x`, and compare the default selection of `ps` with requests for every process. Keep these platform-specific fixtures isolated from the host.

## Method and sources

Forty review groups inspected upstream option tables, dispatch, implementations and fixtures alongside the Lean parsers, shared modules and execution paths. A second review checked for delegation, aliases, platform conditions and overstated conclusions. File and line references were checked against the snapshots. They point to relevant code, often the option parser or a specific handler. The absence of support may require following that code into another module.

Use the exact versions below to resolve source references. Coreutils, BusyBox, procps-ng, util-linux and shadow use pinned development snapshots. Other projects use the named release sources. The README places `more` under Coreutils, but the comparator is util-linux, matching the repository’s tests. The Login rows use shadow. The BusyBox `selinuxenabled` finding also follows the [library call](https://github.com/SELinuxProject/selinux/blob/f7a94d7695754094712d81d725965466cd06e575/libselinux/src/enabled.c#L11) to its [mount check](https://github.com/SELinuxProject/selinux/blob/f7a94d7695754094712d81d725965466cd06e575/libselinux/src/init.c#L31).

- [GNU Coreutils fe71ff3d6f8a](https://github.com/coreutils/coreutils/tree/fe71ff3d6f8a8e1c512883c4153ec629a5e4cb2d)
- [util-linux 1bd40cb3c9d8](https://github.com/util-linux/util-linux/tree/1bd40cb3c9d873903adf1181b6e40036e0f9eed4)
- [BusyBox 9a522fa7e410](https://git.busybox.net/busybox/tree/?id=9a522fa7e410551a7099b8a94a124b5b681d0148)
- [shadow a2d2e05592a5](https://github.com/shadow-maint/shadow/tree/a2d2e05592a55e2039d06dd81ec61e35d53a2a55)
- [procps-ng c7c0e8acd42d](https://gitlab.com/procps-ng/procps/-/tree/c7c0e8acd42d25a0cdc038e4e9bbb57cd1d61686)
- [GNU Findutils 4.10.0](https://ftp.gnu.org/gnu/findutils/findutils-4.10.0.tar.xz)
- [GNU grep 3.12](https://ftp.gnu.org/gnu/grep/grep-3.12.tar.xz)
- [GNU sed 4.9](https://ftp.gnu.org/gnu/sed/sed-4.9.tar.xz)
- [GNU Diffutils 3.12](https://ftp.gnu.org/gnu/diffutils/diffutils-3.12.tar.xz)
- [GNU tar 1.35](https://ftp.gnu.org/gnu/tar/tar-1.35.tar.xz)
- [ACL 2.3.2](https://download.savannah.gnu.org/releases/acl/acl-2.3.2.tar.xz)
- [Debian hostname 3.25](https://deb.debian.org/debian/pool/main/h/hostname/hostname_3.25.tar.xz)
- [libselinux (BusyBox dependency) f7a94d769575](https://github.com/SELinuxProject/selinux/tree/f7a94d7695754094712d81d725965466cd06e575)
