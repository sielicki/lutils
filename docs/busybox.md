<!-- SPDX-License-Identifier: Apache-2.0 -->
# BusyBox command coverage

Each command has its own executable in `bazel-bin/bin/`. A **Yes** in the
[utility table](../README.md) means an entry point exists and has tests.
Check the modes below before substituting one in a script.

## Streams, checksums and text

| Commands | Supported uses |
| --- | --- |
| `egrep`, `fgrep` | Run the grep engine with extended regular expressions or fixed strings. |
| `dos2unix`, `unix2dos` | Convert standard input or replace named files. `-u` and `-d` select the direction. File operands follow symlinks and replace the resolved target, leaving other hard links on the old inode. |
| `strings`, `hd`, `xxd` | Extract printable runs, produce canonical hex dumps, or format and reverse hex data. |
| `crc32`, `sha3sum` | Compute CRC-32 or SHA-3. The SHA-3 default is 224 bits. Use `-a 256`, `-a 384` or `-a 512` for other standard widths. |
| `uuencode`, `uudecode` | Encode or decode traditional uuencoding and Base64 envelopes. Use `uudecode -o -` to send decoded bytes to standard output. |
| `pipe_progress`, `ts` | Copy bytes with activity dots on standard error, or prefix lines with UTC, elapsed or inter-line timestamps. |
| `ascii`, `clear`, `reset`, `ttysize` | Print the ASCII table, clear a terminal, restore common terminal modes, or query dimensions. |
| `less`, `scriptreplay` | Copy to redirected output or replay a typescript with a timing file. Interactive paging is unavailable. |
| `dc`, `[[` | Evaluate integer stack arithmetic or test predicates. Pass the closing `]]` explicitly. The shell handles quoting and expansion. |

## Archives and compression

Use `-c` with named files to write to standard output and keep the inputs.
Without `-c`, gzip and bzip2 filters write a new file beside each regular,
single-link input and remove the input on success. Use `-k` to keep it.
Publishing the result requires hard links and refuses existing destinations.
Use trusted directories because the final identity check and removal are
separate operations. The filters buffer data in memory.
For example, after building
`//:gzip` and `//:gunzip`, run

```sh
bazel-bin/bin/gzip -c README.md | bazel-bin/bin/gunzip -c | cmp - README.md
```

| Commands | Supported uses |
| --- | --- |
| `gzip`, `bzip2` | Compress, decode with `-d`, or test with `-t`. |
| `gunzip`, `bunzip2`, `uncompress` | Decode gzip, bzip2 or UNIX compress streams respectively. |
| `lzop` | Encode LZO1X in `.lzo` containers, decode with `-d`, or verify with `-t`. Named files keep their inputs. `-c` writes to stdout. Decoding allows 64 MiB per block and 256 MiB total per input. Filters and multipart archives are unsupported. |
| `xz`, `lzma` | Compress XZ or LZMA-alone streams. Use `-d` to decode or `-t` to test them. |
| `unxz`, `unlzma` | Decode XZ or LZMA-alone streams. |
| `zcat`, `bzcat`, `xzcat`, `lzcat` | Decode the corresponding format to standard output without an explicit `-c`. |
| `ar`, `cpio` | List or print ar members with `t` and `p`, or list or stream newc members with `-t` and `-i --to-stdout`. No extraction to disk. |
| `unzip` | List with `-l`, print with `-p`, or verify with `-t`. A named ZIP archive extracts into the current directory by default. Use `-q` for quiet extraction. Only regular files and directories are supported. Extraction refuses existing files, symlinks and unsafe member paths. |
| `rpm2cpio` | Stream a compressed RPM payload after checking header bounds and cpio magic. This does not verify package signatures. |

The [Lean codecs](../Lutils/Compression/) operate on byte arrays. They
check format-specific headers and checksums before returning data.
ZIP supports stored, DEFLATE, bzip2, LZMA, XZ and Zstandard members.
Encrypted and multi-disk archives are unsupported. Allow space in memory
for the expanded data. Encoders favor simple strategies and can produce
larger files than other implementations.

## Files and commands

| Commands | Supported uses |
| --- | --- |
| `tree`, `which` | Walk directories or search PATH. |
| `getopt` | Parse short options and `-l` long options. Use `name:` for required arguments or `name::` for optional ones. Long names accept letters, digits, hyphens, underscores and dots. |
| `fsync`, `readahead`, `fallocate` | Flush files, request read-ahead, or allocate a byte range. Allocation preserves existing contents. |
| `getfattr`, `setfattr`, `lsattr` | Inspect extended attributes, set or remove text values under `user.*`, or list Linux inode flags. |
| `envdir`, `envuidgid` | Start a command with variables from files or with UID and GID environment variables. The latter keeps the caller's credentials. |
| `mim` | Run a trusted Mimfile with `/bin/sh`. Use `-f FILE`, `-e` or `-u`. The preamble runs before target selection. Give an explicit target when the first header lists aliases such as `build\|all:`. Only literal names are supported. |
| `flock`, `run-parts`, `svok` | Lock a descriptor or command, run scripts in filename order, or check for a supervision pipe reader. Preview script selection with `run-parts --test DIR`. |
| `time`, `usleep` | Measure a command's elapsed and CPU time or sleep for a microsecond count. |

## System reporting

Most of these commands require Linux kernel interfaces. Results reflect the
processes, filesystems and devices visible to the caller.

| Commands | Supported uses |
| --- | --- |
| `minips`, `pstree`, `lsof`, `fuser` | Inspect processes, ancestry, open descriptors and users of regular files. |
| `taskset`, `chrt`, `ionice` | Query affinity, scheduling policy and priority, or I/O priority. These modes leave the target unchanged. |
| `killall` | Match literal Linux process names and signal via pidfds, excluding init and self. Use `-0` to probe without delivering a signal. |
| `iostat`, `mpstat`, `ipcs` | Take snapshots of CPU and disk counters or System V IPC objects and limits. |
| `lsmod`, `lspci`, `lsscsi`, `lsusb` | List modules and hardware from procfs or sysfs. |
| `fgconsole`, `runlevel` | Read the active virtual terminal or a runlevel record from the login database. |
| `findfs`, `losetup`, `rdev`, `volname` | Resolve device aliases, report loop mappings, locate the root device, or read an ISO volume label. |
| `dnsdomainname`, `ipcalc`, `dumpleases` | Print the local canonical host's domain, calculate IPv4 network values, or read a BusyBox DHCP lease database. |
| `getenforce`, `getsebool`, `selinuxenabled`, `sestatus` | Read SELinux state and boolean values without changing policy. |

The [reference cases](../tests/command_cases/) compare deterministic output
and file effects. [Focused checks](../tests/applets/) cover live pipes,
descriptors and host-specific behavior. See the [generated report](../tests/STATUS.md)
for individual results.
