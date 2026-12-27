<!-- SPDX-License-Identifier: Apache-2.0 -->
# File and process applets

These applets implement a subset of their usual Unix interfaces.
See [the file checks](../tests/applets/check_files.py) and the dedicated
[ln](../tests/applets/check_ln.py) and [readlink](../tests/applets/check_readlink.py) cases.

- `ls`, `dir` and `vdir` share `-1` for one entry per line and `-l` for long listings with permissions, owner, group, size, local modification time and symlink targets. `dir` defaults to columns. `vdir` keeps its compact default of link count, byte size, modification time in epoch seconds and name. Use `-F` to classify entries including executables, `--file-type` to omit executable markers, or `-p` to mark only directories. `-H` follows command-line symlinks and `-L` follows all links.
  Use `-v` or `--sort=version` to list `pkg2` before `pkg10`. When versions compare equal, the original filename bytes break the tie.
- `cp` and `mv` accept `-t DIR` or `--target-directory=DIR` with one or more sources. Use `-T` or `--no-target-directory` to name the destination exactly. Add `-v` to report each copy or move.
- `cp` follows source symlinks by default for ordinary copies and preserves them for recursive copies. Use `-L` to follow links, `-H` to follow only command-line links or `-P` to preserve them. `-l` hard-links regular source files into the output. New files inherit source permissions subject to the umask. Use `--no-preserve=mode` for default creation permissions. `-p` preserves modes, ownership where permitted and timestamps. `-a` also recurses and preserves regular-file hard links. Select attributes with `--preserve=mode,ownership,timestamps,links,xattr`. `--reflink=auto` can clone new files on Linux. Special files are unsupported.
  On Linux, preserving mode includes POSIX access ACLs and directory default ACLs.
  If the source lacks an ACL, `cp` clears the corresponding destination ACL to avoid
  granting access through a stale or inherited entry.
  `--preserve=xattr` requires copying `user.*` attributes on regular files and directories.
  `-a` and `--preserve=all` attempt the same attribute copy without failing on user attribute errors.
  The latter warns about errors other than unavailable support. Security labels, file capabilities,
  trusted attributes and symlink attributes are outside this subset.
  Preserving directory metadata keeps the source and destination open until their children
  have been copied. Deep trees can reach the open file limit when using these options.
  `-f` retries a failed open by replacing a regular destination. `--remove-destination`
  replaces the entry even if it was writable, leaving its other hard links untouched.
  `--update=none` skips existing entries and `--update=older` skips newer or equal files.
  Use `-b`, `--backup=numbered`, or `-b -S .bak` to keep a backup. Replacement copies
  are staged in the destination directory. Copying an entry over its own name is
  refused even with `-fb`.
- `ln` creates hard links, with `-P` (default) to link the source symlink itself or `-L` to follow it. `-s` creates symbolic links and `-r` makes them relative to the link directory. Use `-f` to replace existing entries, `-n` to avoid following a destination directory symlink and `-v` to report each link. Supports multiple targets, `-T` and `-t DIR`.
- `readlink` prints raw symlink targets, including dangling or relative targets, and supports `-z` for NUL output or `-f`, `-e`, `-m` for canonicalization.
- `mktemp` creates a private file, or a directory with `-d`. It replaces the final run of Xs in a template, which must contain at least three consecutive Xs. Use `-p DIR` or `--tmpdir=DIR` to choose the directory. With `-t` or without a template it uses `$TMPDIR` or `/tmp`.
- `uuidgen` supports random v4 and the v3 DNS form `-n @dns -N NAME -m`. `mcookie` reads 16 bytes from `/dev/urandom`.
- `tty` checks standard input and uses Linux procfs for device names. `-s` suppresses output. `nologin` always refuses login with the default message.
- `env` supports `-i`, `-u NAME`, assignments and command execution. Printing inherited entries uses Linux procfs.
- `timeout [-k GRACE] DURATION COMMAND ...` sends TERM at the deadline. Use `-k` or `--kill-after` with a positive grace interval to send KILL if the child is still running. A zero duration disables the timeout.
- `xargs` buffers UTF-8 input and supports quoting, `-0`, `-d`, `-n N`, `-r`, simple line replacement with `-I` and parallel workers with `-P N`. Short options may be combined as in `-0rn1`. A process count of zero removes the worker limit. Default output joins arguments with spaces.
- `touch` updates both timestamps by default. Use `-a` or `-m` to select one and `-c` to skip missing files. `-r FILE` copies timestamps, `-t` accepts `YYYYMMDDhhmm[.ss]`, and `-d` accepts epoch, ISO and `stat %y` timestamps. Dates without an offset use UTC.
- `install` creates new files with mode 0755 by default. Use `-m` for octal or symbolic modes, `-D` for parents, `-d` for directories, `-p` for timestamps and `-t` or `-T` to control the destination. With `-s`, `install` runs `strip` or the command named by `--strip-program` on a private temporary copy. Existing files are protected from overwrites.
- `truncate -s SIZE` checks and resizes a single-link regular file through the same open descriptor. Extensions can be sparse. `-c` skips missing files.
- `shred [-n N] [-z] [-x] FILE` overwrites a single-link regular file and normally rounds its length up to a filesystem block. Use `-x` or `--exact` to preserve the length and `-z` to finish with zeros. Use only in trusted directories. Old copies can remain on storage.
- `find` accepts multiple roots or NUL-separated UTF-8 starting points from `-files0-from FILE` (`-` reads stdin), physical traversal (`-P`), following root symlinks (`-H`) or following all links (`-L`), depth limits, grouping, negation, conjunction and disjunction. `-O2` reorders adjacent tests to check names before types and inode data. Filters include `-size`, shell globs for names, paths and link targets, whole-path regexes (common Emacs syntax or POSIX ERE), `-type` and `-xtype` for files, directories and links, `-empty`, access checks, octal permissions, `-samefile`, `-newer` and `-newermt` (calendar dates, timestamps with seconds, `@SECONDS` or `now`). Actions include `-print`, `-print0`, `-fprint`, `-fprint0`, `-ls`, a shared subset of `-printf` and `-fprintf`, `-quit`, `-prune`, `-delete` (implies depth-first postorder), and `-exec` or `-execdir` ending in `;` or `{} +`. Use destructive actions only on trusted trees that cannot change concurrently.
- `du` reports allocated space per operand in KiB. Use `--apparent-size` for logical size or `-b` for logical size in bytes. Each entry counts independently, including hard links.
- `stat -c` supports `%s`, `%n`, `%h`, `%X`, `%Y`, `%x`, `%y`, `%F` and `%%`. `--printf` interprets common backslash escapes and omits the final newline. Human-readable timestamps are UTC with nanoseconds.
- `realpath` supports `--relative-to` and `--relative-base` along with clustered options such as `-ms` for lexical paths with missing components.
- `updatedb -U ROOT -o NEW_DATABASE` builds a NUL-delimited list of full paths in memory. `locate -d DATABASE TEXT` searches it for literal substrings. This private format differs from plocate. The new database is set to mode 0600. Keep it in a private directory because all stored names are visible to readers.
- `dd` reads from `if=` or stdin and writes to `of=` or stdout. Use `bs=` or separate `ibs=` and `obs=` up to 16 MiB. Sizes and counts accept products such as `2x4K` and suffixes such as `b`, `kB`, `K` and `MiB`. `skip=` and `count=` use input records. `iflag=fullblock` combines short reads and `conv=sync` pads short records with zeros. Use `status=none` or `status=noxfer` for less output.
- `dd` creates new output files exclusively for ordinary stdin copies. With a named input, `seek=` or `conv=notrunc`, an existing single-link regular file distinct from the input can be updated. `seek=` skips output records. The file is truncated to the starting offset before copying unless `conv=notrunc` preserves the unwritten tail.
- `split [-b N|-l N] [FILE [PREFIX]]` streams the input in 64 KiB chunks and uses two-letter suffixes. `csplit FILE LINE|/PATTERN/` buffers the input and splits once at a line number or a supported grep pattern.
- `split` and `csplit` create new output files exclusively. A failed operation can leave partial output files.
- `tar` creates USTAR archives with `-cf`, lists with `-tf`, writes regular-file contents with `-xOf` and extracts trees with `-xf`. It also accepts traditional option clusters (`xf`), `-C`, `--mode=+w`, `--warning=no-timestamp`, `--sort=name` and `--mtime` with epoch or ISO dates. Creation supports numeric `--owner` and `--group`, `--numeric-owner`, shell-expanded operands with `--wildcards`, and repeated `--transform` BRE substitutions with an optional `g` flag. It reads GNU and PAX long names. The gzip, bzip2, XZ and Zstandard filters run in Lean. Archives and decompressed data are buffered in memory.
- Extraction rejects traversal, special files, overwrites and links to unextracted targets. It preserves ordinary permissions subject to umask and restores whole-second modification times on new files and directories. An error may leave some entries behind.
- `diff3 -m LEFT BASE RIGHT` merges aligned lines of newline-terminated UTF-8 text. One-sided changes may add or remove lines. When both sides change, equal line numbers must correspond. Conflicts produce markers and status 1.

Use trusted directories for file operations. The runtime provides separate
metadata checks and opens, so callers must prevent concurrent path changes.
An interrupted overwrite can leave partial data.
