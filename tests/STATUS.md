# Utility test status

Generated 2026-12-24 16:44 UTC by [the full conformance report generator](report.py).

**2720/2877 checks pass.** Coverage: 168/168 distinct utilities have tests; 168/168 implemented utilities have tests. The table includes all 172 project and utility rows tracked in the README.

The expanded corpus has 2832 executions but only 1702 distinct test configurations after collapsing source-family duplicates while retaining locale variants. The eight utilities with the most passing checks account for 837/2720 passes: `b2sum` (146), `basename` (122), `tail` (108), `wc` (97), `dirname` (97), `sort` (92), `cat` (91), `uniq` (84).

Reference-backed corpus cases run under both C and C.UTF-8. Literal expectations, imported uutils cases, and GNU Perl suites run in C.

Corpus checks by locale: `C` 1353/1433, `C.UTF-8` 1322/1399.

GNU and uutils agree on 1117/1124 shared corpus inputs. This is reference agreement, not `lutils` conformance.

Reference disagreements: `mkdir/existing-without-parents` [C], `mkdir/existing-without-parents` [C.UTF-8], `mkdir/parent-is-file` [C], `mkdir/parent-is-file` [C.UTF-8], `wc/unicode-character-count` [C], `wc/unicode-display-width` [C], `wc/unicode-word-separator` [C].

The four GNU Perl suites executed 198 named subcases (`basename` 35, `dirname` 22, `head` 63, `seq` 78). They count as four suite checks in the headline.

Curated behavioral cases add 922 executions across 55 utilities. 104 utilities still have only a baseline reference case. See the focused checks for additional coverage. Privileged and interactive commands need isolated system fixtures before positive paths can be checked.

Each cell is passed/total. `—` means no test in that source. An imported check is a ported uutils case; a GNU suite counts as one suite check. The same utility appears in multiple project rows with the same test counts; the headline counts each check once. The focused applet smoke checks run separately from these reference cases.

| Project    | Utility      | Implemented   | GNU   | uutils   | NetBSD   | FreeBSD   | Behavior   | Basic   | Imported   | GNU suite   | Total   | Result   |
|------------|--------------|---------------|-------|----------|----------|-----------|------------|---------|------------|-------------|---------|----------|
| Coreutils  | `[`          | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `arch`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `b2sum`      | Yes           | 76/76 | 70/70    | —        | —         | —          | —       | —          | —           | 146/146 | Passing  |
| Coreutils  | `base32`     | Yes           | 26/26 | 22/22    | —        | —         | —          | —       | —          | —           | 48/48   | Passing  |
| Coreutils  | `base64`     | Yes           | 28/28 | 24/24    | —        | —         | —          | —       | —          | —           | 52/52   | Passing  |
| Coreutils  | `basename`   | Yes           | 48/48 | 48/48    | 12/12    | —         | —          | —       | 13/13      | 1/1         | 122/122 | Passing  |
| Coreutils  | `basenc`     | Yes           | 40/40 | 40/40    | —        | —         | —          | —       | —          | —           | 80/80   | Passing  |
| Coreutils  | `cat`        | Yes           | 48/48 | 42/42    | 1/2      | —         | —          | —       | —          | —           | 91/92   | Failing  |
| Coreutils  | `chgrp`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `chmod`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `chown`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `chroot`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `cksum`      | Yes           | 26/26 | 26/26    | —        | —         | —          | —       | —          | —           | 52/52   | Passing  |
| Coreutils  | `comm`       | Yes           | 30/30 | 28/28    | —        | —         | 4/4        | —       | —          | —           | 62/62   | Passing  |
| Coreutils  | `cp`         | Yes           | 20/24 | 20/24    | —        | —         | 18/18      | —       | —          | —           | 58/66   | Failing  |
| Coreutils  | `csplit`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `cut`        | Yes           | 36/36 | 30/30    | —        | —         | —          | —       | —          | —           | 66/66   | Passing  |
| Coreutils  | `date`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `dd`         | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `df`         | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `dir`        | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `dircolors`  | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `dirname`    | Yes           | 38/38 | 38/38    | 9/9      | —         | —          | —       | 11/11      | 1/1         | 97/97   | Passing  |
| Coreutils  | `du`         | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `echo`       | Yes           | 30/30 | 30/30    | —        | —         | —          | —       | 12/12      | —           | 72/72   | Passing  |
| Coreutils  | `env`        | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `expand`     | Yes           | 26/26 | 14/14    | —        | —         | —          | —       | —          | —           | 40/40   | Passing  |
| Coreutils  | `expr`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `factor`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `false`      | Yes           | 2/2   | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `fmt`        | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `fold`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `groups`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `head`       | Yes           | 36/36 | 36/36    | —        | 7/7       | —          | —       | —          | 1/1         | 80/80   | Passing  |
| Coreutils  | `hostid`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `hostname`   | Yes           | —     | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Coreutils  | `id`         | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `install`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `join`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `kill`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `link`       | Yes           | 14/14 | 6/6      | —        | —         | —          | —       | —          | —           | 20/20   | Passing  |
| Coreutils  | `ln`         | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `logname`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `ls`         | Yes           | 36/36 | 36/36    | —        | —         | —          | —       | —          | —           | 72/72   | Passing  |
| Coreutils  | `md5sum`     | Yes           | 32/32 | 32/32    | —        | —         | —          | —       | —          | —           | 64/64   | Passing  |
| Coreutils  | `mkdir`      | Yes           | 15/20 | 14/20    | —        | —         | —          | —       | —          | —           | 29/40   | Failing  |
| Coreutils  | `mkfifo`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `mknod`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `mktemp`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `more`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `mv`         | Yes           | 36/36 | 22/22    | —        | —         | —          | —       | —          | —           | 58/58   | Passing  |
| Coreutils  | `nice`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `nl`         | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `nohup`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `nproc`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `numfmt`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `od`         | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `paste`      | Yes           | 30/30 | 20/20    | —        | —         | —          | —       | —          | —           | 50/50   | Passing  |
| Coreutils  | `pathchk`    | Yes           | —     | —        | —        | —         | —          | 1/2     | —          | —           | 1/2     | Failing  |
| Coreutils  | `pinky`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `pr`         | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `printenv`   | Yes           | 6/6   | 6/6      | —        | —         | —          | —       | —          | —           | 12/12   | Passing  |
| Coreutils  | `printf`     | Yes           | 2/2   | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `ptx`        | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `pwd`        | Yes           | 18/18 | 4/4      | —        | —         | —          | —       | —          | —           | 22/22   | Passing  |
| Coreutils  | `readlink`   | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `realpath`   | Yes           | 32/32 | 26/26    | —        | —         | —          | —       | —          | —           | 58/58   | Passing  |
| Coreutils  | `rm`         | Yes           | 24/24 | 24/24    | —        | —         | —          | —       | —          | —           | 48/48   | Passing  |
| Coreutils  | `rmdir`      | Yes           | 2/2   | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `seq`        | Yes           | 18/18 | 18/18    | —        | 0/1       | —          | —       | 5/5        | 1/1         | 42/43   | Failing  |
| Coreutils  | `sha1sum`    | Yes           | 28/28 | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha224sum`  | Yes           | 28/28 | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha256sum`  | Yes           | 34/34 | 34/34    | —        | —         | —          | —       | —          | —           | 68/68   | Passing  |
| Coreutils  | `sha384sum`  | Yes           | 28/28 | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha512sum`  | Yes           | 28/28 | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `shred`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `shuf`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `sleep`      | Yes           | 2/2   | 2/2      | —        | —         | 2/2        | —       | —          | —           | 6/6     | Passing  |
| Coreutils  | `sort`       | Yes           | 46/46 | 46/46    | —        | —         | —          | —       | —          | —           | 92/92   | Passing  |
| Coreutils  | `split`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `stat`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `stdbuf`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `stty`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `sum`        | Yes           | 8/8   | 8/8      | —        | —         | —          | —       | —          | —           | 16/16   | Passing  |
| Coreutils  | `sync`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `tac`        | Yes           | 12/12 | 12/12    | —        | —         | —          | —       | —          | —           | 24/24   | Passing  |
| Coreutils  | `tail`       | Yes           | 52/52 | 52/52    | —        | 4/4       | —          | —       | —          | —           | 108/108 | Passing  |
| Coreutils  | `tee`        | Yes           | 4/4   | 4/4      | —        | —         | —          | —       | —          | —           | 8/8     | Passing  |
| Coreutils  | `test`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `timeout`    | Yes           | —     | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `touch`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `tr`         | Yes           | 30/30 | 26/26    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `true`       | Yes           | 2/2   | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `truncate`   | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `tsort`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `tty`        | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `uname`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `unexpand`   | Yes           | 28/28 | 22/22    | —        | —         | —          | —       | —          | —           | 50/50   | Passing  |
| Coreutils  | `uniq`       | Yes           | 42/42 | 42/42    | —        | —         | —          | —       | —          | —           | 84/84   | Passing  |
| Coreutils  | `unlink`     | Yes           | 18/18 | 10/10    | —        | —         | —          | —       | —          | —           | 28/28   | Passing  |
| Coreutils  | `uptime`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `users`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `vdir`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `wc`         | Yes           | 50/50 | 47/50    | —        | —         | —          | —       | —          | —           | 97/100  | Failing  |
| Coreutils  | `who`        | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Coreutils  | `whoami`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `yes`        | Yes           | 12/12 | 12/12    | —        | —         | —          | —       | —          | —           | 24/24   | Passing  |
| Findutils  | `find`       | Yes           | 6/6   | —        | —        | —         | 8/12       | —       | —          | —           | 14/18   | Failing  |
| Findutils  | `locate`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Findutils  | `updatedb`   | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Findutils  | `xargs`      | Yes           | 2/4   | —        | —        | —         | 8/8        | —       | —          | —           | 10/12   | Failing  |
| Diffutils  | `cmp`        | Yes           | 38/38 | —        | —        | —         | 4/4        | —       | —          | —           | 42/42   | Passing  |
| Diffutils  | `diff`       | Yes           | 4/4   | —        | —        | —         | 6/6        | —       | —          | —           | 10/10   | Passing  |
| Diffutils  | `diff3`      | Yes           | —     | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| Diffutils  | `sdiff`      | Yes           | —     | —        | —        | —         | 0/2        | —       | —          | —           | 0/2     | Failing  |
| Util-linux | `blockdev`   | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `cal`        | Yes           | —     | —        | —        | —         | 0/2        | —       | —          | —           | 0/2     | Failing  |
| Util-linux | `chcpu`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `ctrlaltdel` | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `dmesg`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `fdisk`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `fsfreeze`   | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `hexdump`    | Yes           | —     | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Util-linux | `kill`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `last`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `lsblk`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `lscpu`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `lsipc`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `lslocks`    | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `lsmem`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `lsns`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `mcookie`    | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `mesg`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `mount`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `mountpoint` | Yes           | —     | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Util-linux | `nologin`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `renice`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `rev`        | Yes           | —     | —        | —        | —         | 17/17      | —       | —          | —           | 17/17   | Passing  |
| Util-linux | `setpgid`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `setsid`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `umount`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Util-linux | `uuidgen`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `free`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `hugetop`    | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `kill`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `pgrep`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `pidof`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pidwait`    | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `pkill`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `pmap`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `ps`         | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pwdx`       | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `skill`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `slabtop`    | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `snice`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `sysctl`     | Yes           | —     | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Procps     | `tload`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `top`        | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `uptime`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `vmstat`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `w`          | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `watch`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Sed        | `sed`        | Yes           | 6/6   | —        | —        | —         | 6/10       | —       | —          | —           | 12/16   | Failing  |
| Tar        | `tar`        | Yes           | —     | —        | —        | —         | 4/6        | —       | —          | —           | 4/6     | Failing  |
| Acl        | `chacl`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Acl        | `getfacl`    | Yes           | —     | —        | —        | —         | 0/2        | —       | —          | —           | 0/2     | Failing  |
| Acl        | `setfacl`    | Yes           | —     | —        | —        | —         | 0/4        | —       | —          | —           | 0/4     | Failing  |
| Hostname   | `hostname`   | Yes           | —     | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Login      | `login`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Login      | `newgrp`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Login      | `su`         | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Grep       | `grep`       | Yes           | 56/56 | —        | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
