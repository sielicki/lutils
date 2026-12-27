<!-- SPDX-License-Identifier: Apache-2.0 -->
# System interfaces

The Lean applets parse a small subset of the usual command syntax. They call
the operating system through [the native modules](../native/). CI targets
Linux, with unprivileged smoke checks in
[check_posix.py](../tests/applets/check_posix.py). Build with system C and C++
compilers and the host development headers. Run as an ordinary user. Never
install the binary setuid or setgid.

## Accounts and sessions

- `whoami`, `id` and `groups` describe the effective account. `id` accepts
  `-u` or `-g` with optional `-n`. `logname` uses the controlling login
  session and can fail in a container. `hostid` prints the numeric host ID.
- `who [FILE]` and `users [FILE]` read Linux utmpx records. `last [-f FILE]`
  lists logins in reverse order from wtmp without pairing logouts.
  `pinky` has a compact session view and a `-l USER` account lookup.
- `login -f USER` starts a login shell for the **current account only**,
  sets its home and account variables, and changes to its home directory.
  `su USER [-c COMMAND]` also requires the current account.
  Neither authenticates, switches users, or records a login. Do not use
  these commands as an authentication service.
- `newgrp GROUP` requests a group change with the caller's existing kernel
  permissions and starts the account shell. It does not grant new privileges.

## Files and devices

- `chmod` accepts octal and symbolic modes, including permission copies,
  conditional `X` and ordered changes like `u+w,u-s,g-s`. Omitting the class
  respects the process umask. Recursive traversal (`-R`) skips symlinks
  encountered inside a directory. Use trusted trees that cannot change
  concurrently.
- `chown` accepts USER, USER:GROUP or :GROUP. `chgrp` takes a group. Both
  accept names and numeric IDs and follow symlinks on explicit paths.
- `mkfifo NAME...` and `mknod NAME p` create FIFOs with the current umask.
- `df [-k] [PATH...]` reports blocks in KiB for each path, defaulting to
  the current directory. `sync` calls sync without operands or fsync per file.
- Lean decodes Linux ACL extended attributes, resolves permissions and formats
  entries. The bindings read and write attributes and look up accounts.
  `getfacl -c FILE` and `chacl -l FILE` show entries. `setfacl --set=ACL FILE`
  and `chacl ACL FILE` replace the entire access ACL. `setfacl -m ACL FILE`
  edits entries while keeping the file open through `/proc/self/fd`.
- `blockdev` supports read-only queries `--getsize64`, `--getss` and `--getro`.
  `ctrlaltdel` reads the kernel setting and takes `hard` or `soft` to change it.
  `umount` takes a single mountpoint. `fsfreeze` supports freeze and thaw.
  These changes require OS permissions and can disrupt a running system.
  CI exercises error handling without changing real mounts or kernel settings.

## Processes and terminals

- `kill` accepts positive PIDs and numbers or common signal names. `skill`
  accepts a single PID with `-p`. `pkill [-SIGNAL] -x NAME` matches exact
  kernel command names with Linux pidfds. PID 1 and self are excluded.
- `renice [-n] PRIORITY [-p] PID...` and `snice [+PRIORITY] -p PID` set
  absolute priority. `nice` prints the current value or runs a command with
  an adjustment. The supported range is -20 through 19.
- `setsid` and `setpgid` start commands in a new session or process group
  without forking. `nohup` ignores SIGHUP and redirects terminal streams,
  using nohup.out in the working directory. `chroot NEWROOT COMMAND...`
  changes the root and working directory before executing the command.
- `stty` prints selected flags, reports `size`, or accepts `echo` and `-echo`.
  `mesg [y|n]` reads or changes group write access to the terminal on stderr.
