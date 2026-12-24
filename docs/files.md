# File and process applets

These applets implement a subset of their usual Unix interfaces.
See [the file checks](../tests/applets/check_files.py) and the dedicated
[ln](../tests/applets/check_ln.py) and [readlink](../tests/applets/check_readlink.py) cases.

- `dir` and `vdir` support `-1` through the `ls` engine. `dir` uses columns for a single directory. `vdir` defaults to link count, byte size, modification time in epoch seconds and name. Owner and mode fields are unavailable.
- `ln TARGET [LINK_NAME]` makes a hard link by default. `-s` or `--symbolic` stores the target exactly as supplied, including relative and dangling paths. Existing names are preserved.
- `readlink` prints raw symlink targets, including dangling or relative targets, and supports `-z` for NUL output or `-f`, `-e`, `-m` for canonicalization.
- `mktemp` creates private temporary names with the runtime. Use `-d` for a directory. Templates are unsupported.
- `uuidgen` supports random v4 and the v3 DNS form `-n @dns -N NAME -m`. `mcookie` reads 16 bytes from `/dev/urandom`.
- `tty` checks standard input and uses Linux procfs for device names. `-s` suppresses output. `nologin` always refuses login with the default message.
- `env` supports `-i`, `-u NAME`, assignments and command execution. Printing inherited entries uses Linux procfs.
- `timeout DURATION COMMAND ...` uses sleep duration syntax and sends TERM to a new process group. A zero duration disables the timeout. There is no escalation if the child ignores TERM.
- `xargs` buffers UTF-8 input and supports quoting, `-0`, `-n N`, `-r` and simple line replacement with `-I`. Default output joins arguments with spaces.
- `touch` updates access and modification times to now and creates missing files unless `-c` or `--no-create` is given.
- `install` copies one regular file to a new executable file with mode 0755. `-d` creates directories using the process umask.
- `truncate -s SIZE` creates, shrinks or extends single-link regular files by absolute byte count, reading to the new position and writing zeros for extensions.
- `shred [-n N] [-z] FILE` overwrites the visible bytes of a single regular file with one link. Use only in trusted directories. It provides no guarantee of secure erasure, synced storage, or removal of old copies.
- `find` walks one path without following symlinks, with optional `-maxdepth`, `-type f|d|l`, `-empty`, a name containing at most one `*`, and final `-print` or `-print0`.
- `du` prints one apparent-size summary per operand in KiB, or bytes with `-b`. Each entry counts independently, including hard links. `stat -c` supports %s, %n, %h, %X, %Y, %F and %%.
- `updatedb -U ROOT -o NEW_DATABASE` builds a NUL-delimited list of full paths in memory. `locate -d DATABASE TEXT` searches it for literal substrings. This private format differs from plocate. The new database is set to mode 0600. Keep it in a private directory because all stored names are visible to readers.
- `dd` accepts `if=`, `of=`, decimal `bs=` up to 16 MiB, `count=` and `status=none`.
- `split [-b N|-l N] [FILE [PREFIX]]` uses two-letter suffixes. `csplit FILE LINE|/PATTERN/` splits once at a line number or a supported grep pattern. Both buffer the input.
- These three commands create new output files exclusively. A failed operation can leave partial output files.
- `tar -tf ARCHIVE` lists an uncompressed USTAR archive. `tar -xOf ARCHIVE [MEMBER]...` writes selected regular-file contents to stdout. `tar -xf ARCHIVE [MEMBER]...` creates new regular files in the current directory. It rejects paths with directory components, links and existing names. It applies ordinary permission bits subject to the umask and leaves ownership and timestamps to the system. The archive is buffered in memory. A failure can leave files behind.
- `diff3 -m LEFT BASE RIGHT` merges aligned lines of newline-terminated UTF-8 text. One-sided changes may add or remove lines. When both sides change, equal line numbers must correspond. Conflicts produce markers and status 1.

Use trusted directories for file operations. The runtime provides separate
metadata checks and opens, so callers must prevent concurrent path changes.
An interrupted overwrite can leave partial data.
