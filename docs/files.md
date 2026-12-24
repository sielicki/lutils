# File and process applets

These applets implement a subset of their usual Unix interfaces.
The smoke checks in `tests/applets/check_files.py` cover these forms.

- `dir` and `vdir` use the current `ls` engine. Use `-1` for short listings. Long format is unavailable.
- `ln TARGET [LINK_NAME]` makes a hard link. Existing names are preserved. Symbolic link creation is unsupported.
- `readlink` supports canonicalization modes `-f`, `-e`, `-m` and NUL output. Raw symlink contents are unavailable.
- `mktemp` creates private temporary names with the runtime. Use `-d` for a directory. Templates are unsupported.
- `uuidgen` supports random v4 and the v3 DNS form `-n @dns -N NAME -m`. `mcookie` reads 16 bytes from `/dev/urandom`.
- `tty` checks standard input and uses Linux procfs for device names. `-s` suppresses output. `nologin` always refuses login with the default message.
- `env` supports `-i`, `-u NAME`, assignments and command execution. Printing inherited entries uses Linux procfs.
- `timeout DURATION COMMAND ...` uses sleep duration syntax and sends TERM to a new process group. A zero duration disables the timeout. There is no escalation if the child ignores TERM.
- `xargs` buffers UTF-8 input and supports quoting, `-0`, `-n N`, `-r` and simple line replacement with `-I`. Default output joins arguments with spaces.
- `touch` creates missing files. `-c` skips missing paths. Updating an existing timestamp reports an error.
- `install` copies one regular file to a new executable file with mode 0755. `-d` creates directories using the process umask.
- `truncate -s SIZE` shrinks or extends regular files by absolute byte count, reading to the new position and writing zeros for extensions.
- `shred [-n N] [-z] FILE` overwrites the visible bytes of a single regular file with one link. Use only in trusted directories. It provides no guarantee of secure erasure, synced storage, or removal of old copies.
