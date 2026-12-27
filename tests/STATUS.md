<!-- SPDX-License-Identifier: Apache-2.0 -->
# Utility test status

Generated 2026-12-27 02:29 UTC by [the full conformance report generator](report.py).

**4328/4367 checks pass.** 168/168 distinct utilities have tests. 168/168 implemented utilities have tests. The table includes all 172 project and utility rows tracked in the README.

The corpus runs 4322 checks across 2698 configurations when counting each locale separately and combining duplicate inputs across providers. The eight utilities with the most passing checks account for 898/4328 passes (`b2sum` 146, `basename` 122, `sort` 116, `cp` 114, `tail` 108, `grep` 98, `dirname` 97, `wc` 97).

Reference cases run in `C` and `C.UTF-8` unless a case restricts its locales. Literal expectations, imported uutils cases and GNU Perl suites run in `C`.

Corpus results by locale are `C` 2155/2177, `C.UTF-8` 2128/2145.

GNU and uutils agree on 1587/1604 shared corpus inputs. This comparison uses the two reference binaries directly.

The references differ on `mkdir/existing-without-parents` [C], `mkdir/existing-without-parents` [C.UTF-8], `mkdir/parent-is-file` [C], `mkdir/parent-is-file` [C.UTF-8], `nl/empty-separator` [C], `nl/empty-separator` [C.UTF-8], `nl/unnumbered-padding` [C], `nl/unnumbered-padding` [C.UTF-8], `split/empty-file-ignores-stdin` [C], `split/empty-file-ignores-stdin` [C.UTF-8], `stat/multiline-format` [C], `stat/multiline-format` [C.UTF-8], `uname/duplicate-fields` [C], `uname/duplicate-fields` [C.UTF-8], `wc/unicode-character-count` [C], `wc/unicode-display-width` [C], `wc/unicode-word-separator` [C].

The four GNU Perl suites executed 198 named subcases (`basename` 35, `dirname` 22, `head` 63, `seq` 78). They count as four suite checks in the headline.

The curated matrices and per-command modules define 1668 cases across 98 utilities before locale expansion. 61 utilities have only a baseline case in the corpus.

## Reference corpus depth

Across **168** tracked utilities, the corpus defines **1333** distinct reference inputs and **35** literal inputs.

- No corpus cases **0**
- Literal expectations only **0**
- Utilities with one reference input **67**
- Utilities with two to four reference inputs **9**
- Possible validation-only coverage **24** — `blockdev`, `chcpu`, `chroot`, `ctrlaltdel`, `df`, `dmesg`, `fdisk`, `fsfreeze`, `hugetop`, `last`, `locate`, `login`, `lsblk`, `mcookie`, `mktemp`, `mount`, `newgrp`, `slabtop`, `su`, `tload`, `top`, `umount`, `w`, `watch`

The validation flag means every reference input has an argument containing the word `invalid`, `missing` or `nonexistent`. Review these for a safe positive case.

Counts use arguments, stdin, files, directories, symlinks and PWD once per utility across locales and providers. They describe available cases before CI selection. GNU Perl suites, imported uutils tests and standalone checks are excluded.

<details><summary>All utilities by reference input count</summary>

| Utility | Reference inputs | Literal inputs | Reference providers |
| --- | ---: | ---: | --- |
| `arch` | 1 | 0 | gnu |
| `blockdev` | 1 | 0 | util-linux |
| `chacl` | 1 | 0 | acl |
| `chcpu` | 1 | 0 | util-linux |
| `chgrp` | 1 | 0 | gnu |
| `chown` | 1 | 0 | gnu |
| `chroot` | 1 | 0 | gnu |
| `ctrlaltdel` | 1 | 0 | util-linux |
| `df` | 1 | 0 | gnu |
| `dircolors` | 1 | 0 | gnu |
| `dmesg` | 1 | 0 | util-linux |
| `false` | 1 | 0 | gnu, uutils |
| `fdisk` | 1 | 0 | util-linux |
| `fmt` | 1 | 0 | gnu |
| `fold` | 1 | 0 | gnu |
| `free` | 1 | 0 | procps |
| `fsfreeze` | 1 | 0 | util-linux |
| `getfacl` | 1 | 0 | acl |
| `groups` | 1 | 0 | gnu |
| `hostid` | 1 | 0 | gnu |
| `hostname` | 1 | 0 | hostname |
| `hugetop` | 1 | 0 | procps |
| `last` | 1 | 0 | util-linux |
| `locate` | 1 | 0 | plocate |
| `login` | 1 | 0 | shadow |
| `logname` | 1 | 0 | gnu |
| `lsblk` | 1 | 0 | util-linux |
| `lsipc` | 1 | 0 | util-linux |
| `lslocks` | 1 | 0 | util-linux |
| `lsns` | 1 | 0 | util-linux |
| `mcookie` | 1 | 0 | util-linux |
| `mesg` | 1 | 0 | util-linux |
| `mknod` | 1 | 0 | gnu |
| `mktemp` | 1 | 0 | gnu |
| `mount` | 1 | 0 | util-linux |
| `newgrp` | 1 | 0 | shadow |
| `nohup` | 1 | 0 | gnu |
| `nologin` | 1 | 0 | util-linux |
| `pgrep` | 1 | 0 | procps |
| `pidof` | 1 | 0 | procps |
| `pidwait` | 1 | 0 | procps |
| `pinky` | 1 | 0 | gnu |
| `pkill` | 1 | 0 | procps |
| `pmap` | 1 | 0 | procps |
| `pr` | 1 | 0 | gnu |
| `printf` | 1 | 0 | gnu, uutils |
| `ptx` | 1 | 0 | gnu |
| `readlink` | 1 | 0 | gnu |
| `renice` | 1 | 0 | util-linux |
| `rmdir` | 1 | 0 | gnu, uutils |
| `shred` | 1 | 0 | gnu |
| `skill` | 1 | 0 | uutils-procps |
| `slabtop` | 1 | 0 | procps |
| `snice` | 1 | 0 | uutils-procps |
| `stty` | 1 | 0 | gnu |
| `su` | 1 | 0 | shadow-su |
| `tload` | 1 | 0 | procps |
| `top` | 1 | 0 | procps |
| `true` | 1 | 0 | gnu, uutils |
| `truncate` | 1 | 0 | gnu |
| `tty` | 1 | 0 | gnu |
| `umount` | 1 | 0 | util-linux |
| `updatedb` | 1 | 0 | plocate |
| `vmstat` | 1 | 0 | procps |
| `w` | 1 | 0 | procps |
| `watch` | 1 | 0 | procps |
| `whoami` | 1 | 0 | gnu |
| `diff3` | 2 | 0 | gnu |
| `setfacl` | 2 | 0 | acl |
| `sleep` | 2 | 0 | gnu, uutils |
| `tee` | 2 | 0 | gnu, uutils |
| `timeout` | 2 | 0 | gnu |
| `uptime` | 2 | 0 | procps |
| `lscpu` | 4 | 0 | util-linux |
| `lsmem` | 4 | 0 | util-linux |
| `sum` | 4 | 0 | gnu, uutils |
| `tar` | 5 | 0 | tar |
| `id` | 6 | 0 | gnu, uutils |
| `ps` | 6 | 0 | procps |
| `pwdx` | 6 | 0 | procps |
| `setpgid` | 6 | 0 | util-linux |
| `setsid` | 6 | 0 | util-linux |
| `stdbuf` | 6 | 0 | gnu |
| `tac` | 6 | 0 | gnu, uutils |
| `yes` | 6 | 0 | gnu, uutils |
| `link` | 7 | 0 | gnu, uutils |
| `more` | 7 | 0 | util-linux |
| `nice` | 7 | 0 | gnu |
| `nproc` | 7 | 0 | gnu, uutils |
| `sync` | 7 | 0 | gnu, uutils |
| `sysctl` | 7 | 0 | procps |
| `uname` | 7 | 0 | gnu, uutils |
| `[` | 8 | 0 | gnu |
| `dir` | 8 | 0 | gnu, uutils |
| `env` | 8 | 0 | gnu, uutils |
| `kill` | 8 | 0 | gnu, util-linux |
| `sdiff` | 8 | 0 | gnu |
| `vdir` | 8 | 0 | gnu, uutils |
| `csplit` | 9 | 0 | gnu, uutils |
| `dd` | 9 | 0 | gnu, uutils |
| `diff` | 9 | 0 | gnu |
| `join` | 9 | 0 | gnu, uutils |
| `ln` | 9 | 0 | gnu, uutils |
| `mkfifo` | 9 | 0 | gnu, uutils |
| `mountpoint` | 9 | 0 | util-linux |
| `nl` | 9 | 0 | gnu, uutils |
| `numfmt` | 9 | 0 | gnu, uutils |
| `pwd` | 9 | 0 | gnu, uutils |
| `seq` | 9 | 1 | gnu, uutils |
| `split` | 9 | 0 | gnu, uutils |
| `unlink` | 9 | 0 | gnu, uutils |
| `who` | 9 | 0 | gnu |
| `cal` | 10 | 0 | util-linux |
| `du` | 10 | 0 | gnu, uutils |
| `mkdir` | 10 | 0 | gnu, uutils |
| `od` | 10 | 0 | gnu, uutils |
| `printenv` | 10 | 0 | gnu, uutils |
| `shuf` | 10 | 0 | gnu, uutils |
| `tsort` | 10 | 0 | gnu, uutils |
| `users` | 10 | 0 | gnu |
| `uuidgen` | 10 | 0 | util-linux |
| `expr` | 11 | 0 | gnu, uutils |
| `factor` | 11 | 0 | gnu, uutils |
| `pathchk` | 11 | 0 | gnu, uutils |
| `cksum` | 12 | 0 | gnu, uutils |
| `hexdump` | 12 | 0 | util-linux |
| `rm` | 12 | 0 | gnu, uutils |
| `xargs` | 12 | 0 | gnu |
| `base32` | 13 | 0 | gnu, uutils |
| `date` | 13 | 0 | gnu, uutils |
| `expand` | 13 | 0 | gnu, uutils |
| `stat` | 13 | 0 | gnu, uutils |
| `test` | 13 | 0 | gnu, uutils |
| `base64` | 14 | 0 | gnu, uutils |
| `chmod` | 14 | 0 | gnu, uutils |
| `sha1sum` | 14 | 0 | gnu, uutils |
| `sha224sum` | 14 | 0 | gnu, uutils |
| `sha384sum` | 14 | 0 | gnu, uutils |
| `sha512sum` | 14 | 0 | gnu, uutils |
| `unexpand` | 14 | 0 | gnu, uutils |
| `echo` | 15 | 0 | gnu, uutils |
| `paste` | 15 | 0 | gnu, uutils |
| `tr` | 15 | 0 | gnu, uutils |
| `md5sum` | 16 | 0 | gnu, uutils |
| `touch` | 16 | 0 | gnu, uutils |
| `comm` | 17 | 0 | gnu, uutils |
| `rev` | 17 | 0 | util-linux |
| `sha256sum` | 17 | 0 | gnu, uutils |
| `cut` | 18 | 0 | gnu, uutils |
| `head` | 18 | 7 | gnu, uutils |
| `install` | 18 | 0 | gnu, uutils |
| `ls` | 18 | 0 | gnu, uutils |
| `dirname` | 19 | 9 | gnu, uutils |
| `realpath` | 19 | 0 | gnu, uutils |
| `cmp` | 21 | 0 | gnu |
| `uniq` | 21 | 0 | gnu, uutils |
| `mv` | 23 | 0 | gnu, uutils |
| `basename` | 24 | 12 | gnu, uutils |
| `basenc` | 24 | 0 | gnu, uutils |
| `cat` | 24 | 2 | gnu, uutils |
| `find` | 24 | 0 | gnu |
| `sed` | 25 | 0 | gnu |
| `wc` | 25 | 0 | gnu, uutils |
| `tail` | 26 | 4 | gnu, uutils |
| `sort` | 30 | 0 | gnu, uutils |
| `b2sum` | 38 | 0 | gnu, uutils |
| `cp` | 40 | 0 | gnu, uutils |
| `grep` | 49 | 0 | gnu |

</details>

## Results by utility

Each cell is passed/total. `—` means no test in that source. An imported check is a ported uutils case. A GNU suite counts as one suite check. Several projects share utilities. Their rows repeat the same test counts and the headline counts each check once. The focused applet smoke checks run separately from these reference cases.

| Project    | Utility      | Implemented   | GNU   | uutils   | NetBSD   | FreeBSD   | Behavior   | Basic   | Imported   | GNU suite   | Total   | Result   |
|------------|--------------|---------------|-------|----------|----------|-----------|------------|---------|------------|-------------|---------|----------|
| Coreutils  | `[`          | Yes           | 14/14 | —        | —        | —         | —          | 2/2     | —          | —           | 16/16   | Passing  |
| Coreutils  | `arch`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `b2sum`      | Yes           | 76/76 | 70/70    | —        | —         | —          | —       | —          | —           | 146/146 | Passing  |
| Coreutils  | `base32`     | Yes           | 26/26 | 22/22    | —        | —         | —          | —       | —          | —           | 48/48   | Passing  |
| Coreutils  | `base64`     | Yes           | 28/28 | 24/24    | —        | —         | —          | —       | —          | —           | 52/52   | Passing  |
| Coreutils  | `basename`   | Yes           | 48/48 | 48/48    | 12/12    | —         | —          | —       | 13/13      | 1/1         | 122/122 | Passing  |
| Coreutils  | `basenc`     | Yes           | 48/48 | 48/48    | —        | —         | —          | —       | —          | —           | 96/96   | Passing  |
| Coreutils  | `cat`        | Yes           | 48/48 | 42/42    | 1/2      | —         | —          | —       | —          | —           | 91/92   | Failing  |
| Coreutils  | `chgrp`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `chmod`      | Yes           | 26/26 | 26/26    | —        | —         | —          | 2/2     | —          | —           | 54/54   | Passing  |
| Coreutils  | `chown`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `chroot`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `cksum`      | Yes           | 26/26 | 26/26    | —        | —         | —          | —       | —          | —           | 52/52   | Passing  |
| Coreutils  | `comm`       | Yes           | 30/30 | 28/28    | —        | —         | 4/4        | —       | —          | —           | 62/62   | Passing  |
| Coreutils  | `cp`         | Yes           | 64/64 | 32/32    | —        | —         | 18/18      | —       | —          | —           | 114/114 | Passing  |
| Coreutils  | `csplit`     | Yes           | 16/16 | 14/14    | —        | —         | —          | 2/2     | —          | —           | 32/32   | Passing  |
| Coreutils  | `cut`        | Yes           | 36/36 | 30/30    | —        | —         | —          | —       | —          | —           | 66/66   | Passing  |
| Coreutils  | `date`       | Yes           | 24/24 | 24/24    | —        | —         | —          | 2/2     | —          | —           | 50/50   | Passing  |
| Coreutils  | `dd`         | Yes           | 16/16 | 16/16    | —        | —         | —          | 2/2     | —          | —           | 34/34   | Passing  |
| Coreutils  | `df`         | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `dir`        | Yes           | 14/14 | 14/14    | —        | —         | —          | 2/2     | —          | —           | 30/30   | Passing  |
| Coreutils  | `dircolors`  | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `dirname`    | Yes           | 38/38 | 38/38    | 9/9      | —         | —          | —       | 11/11      | 1/1         | 97/97   | Passing  |
| Coreutils  | `du`         | Yes           | 18/18 | 8/8      | —        | —         | —          | 2/2     | —          | —           | 28/28   | Passing  |
| Coreutils  | `echo`       | Yes           | 30/30 | 30/30    | —        | —         | —          | —       | 12/12      | —           | 72/72   | Passing  |
| Coreutils  | `env`        | Yes           | 14/14 | 14/14    | —        | —         | —          | 2/2     | —          | —           | 30/30   | Passing  |
| Coreutils  | `expand`     | Yes           | 26/26 | 14/14    | —        | —         | —          | —       | —          | —           | 40/40   | Passing  |
| Coreutils  | `expr`       | Yes           | 20/20 | 18/18    | —        | —         | —          | 2/2     | —          | —           | 40/40   | Passing  |
| Coreutils  | `factor`     | Yes           | 20/20 | 20/20    | —        | —         | —          | 2/2     | —          | —           | 42/42   | Passing  |
| Coreutils  | `false`      | Yes           | 2/2   | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `fmt`        | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `fold`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `groups`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `head`       | Yes           | 36/36 | 36/36    | —        | 7/7       | —          | —       | —          | 1/1         | 80/80   | Passing  |
| Coreutils  | `hostid`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `hostname`   | Yes           | —     | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Coreutils  | `id`         | Yes           | 10/10 | 10/10    | —        | —         | —          | 2/2     | —          | —           | 22/22   | Passing  |
| Coreutils  | `install`    | Yes           | 34/34 | 18/18    | —        | —         | —          | 2/2     | —          | —           | 54/54   | Passing  |
| Coreutils  | `join`       | Yes           | 16/16 | 16/16    | —        | —         | —          | 2/2     | —          | —           | 34/34   | Passing  |
| Coreutils  | `kill`       | Yes           | 14/14 | —        | —        | —         | 6/14       | 2/2     | —          | —           | 22/30   | Failing  |
| Coreutils  | `link`       | Yes           | 14/14 | 6/6      | —        | —         | —          | —       | —          | —           | 20/20   | Passing  |
| Coreutils  | `ln`         | Yes           | 16/16 | 4/4      | —        | —         | —          | 2/2     | —          | —           | 22/22   | Passing  |
| Coreutils  | `logname`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `ls`         | Yes           | 36/36 | 36/36    | —        | —         | —          | —       | —          | —           | 72/72   | Passing  |
| Coreutils  | `md5sum`     | Yes           | 32/32 | 32/32    | —        | —         | —          | —       | —          | —           | 64/64   | Passing  |
| Coreutils  | `mkdir`      | Yes           | 20/20 | 16/20    | —        | —         | —          | —       | —          | —           | 36/40   | Failing  |
| Coreutils  | `mkfifo`     | Yes           | 16/16 | 16/16    | —        | —         | —          | 2/2     | —          | —           | 34/34   | Passing  |
| Coreutils  | `mknod`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `mktemp`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `more`       | Yes           | —     | —        | —        | —         | 12/12      | 2/2     | —          | —           | 14/14   | Passing  |
| Coreutils  | `mv`         | Yes           | 46/46 | 28/28    | —        | —         | —          | —       | —          | —           | 74/74   | Passing  |
| Coreutils  | `nice`       | Yes           | 12/12 | —        | —        | —         | —          | 2/2     | —          | —           | 14/14   | Passing  |
| Coreutils  | `nl`         | Yes           | 16/16 | 12/16    | —        | —         | —          | 2/2     | —          | —           | 30/34   | Failing  |
| Coreutils  | `nohup`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `nproc`      | Yes           | 12/12 | 12/12    | —        | —         | —          | 2/2     | —          | —           | 26/26   | Passing  |
| Coreutils  | `numfmt`     | Yes           | 16/16 | 16/16    | —        | —         | —          | 2/2     | —          | —           | 34/34   | Passing  |
| Coreutils  | `od`         | Yes           | 18/18 | 18/18    | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| Coreutils  | `paste`      | Yes           | 30/30 | 20/20    | —        | —         | —          | —       | —          | —           | 50/50   | Passing  |
| Coreutils  | `pathchk`    | Yes           | 20/20 | 10/10    | —        | —         | —          | 2/2     | —          | —           | 32/32   | Passing  |
| Coreutils  | `pinky`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `pr`         | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `printenv`   | Yes           | 20/20 | 20/20    | —        | —         | —          | —       | —          | —           | 40/40   | Passing  |
| Coreutils  | `printf`     | Yes           | 2/2   | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `ptx`        | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `pwd`        | Yes           | 18/18 | 4/4      | —        | —         | —          | —       | —          | —           | 22/22   | Passing  |
| Coreutils  | `readlink`   | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `realpath`   | Yes           | 38/38 | 26/26    | —        | —         | —          | —       | —          | —           | 64/64   | Passing  |
| Coreutils  | `rm`         | Yes           | 24/24 | 24/24    | —        | —         | —          | —       | —          | —           | 48/48   | Passing  |
| Coreutils  | `rmdir`      | Yes           | 2/2   | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `seq`        | Yes           | 18/18 | 18/18    | —        | 0/1       | —          | —       | 5/5        | 1/1         | 42/43   | Failing  |
| Coreutils  | `sha1sum`    | Yes           | 28/28 | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha224sum`  | Yes           | 28/28 | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha256sum`  | Yes           | 34/34 | 34/34    | —        | —         | —          | —       | —          | —           | 68/68   | Passing  |
| Coreutils  | `sha384sum`  | Yes           | 28/28 | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha512sum`  | Yes           | 28/28 | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `shred`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `shuf`       | Yes           | 18/18 | 18/18    | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| Coreutils  | `sleep`      | Yes           | 2/2   | 2/2      | —        | —         | 2/2        | —       | —          | —           | 6/6     | Passing  |
| Coreutils  | `sort`       | Yes           | 60/60 | 56/56    | —        | —         | —          | —       | —          | —           | 116/116 | Passing  |
| Coreutils  | `split`      | Yes           | 16/16 | 14/16    | —        | —         | —          | 2/2     | —          | —           | 32/34   | Failing  |
| Coreutils  | `stat`       | Yes           | 24/24 | 16/18    | —        | —         | —          | 2/2     | —          | —           | 42/44   | Failing  |
| Coreutils  | `stdbuf`     | Yes           | 10/10 | —        | —        | —         | —          | 2/2     | —          | —           | 12/12   | Passing  |
| Coreutils  | `stty`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `sum`        | Yes           | 8/8   | 8/8      | —        | —         | —          | —       | —          | —           | 16/16   | Passing  |
| Coreutils  | `sync`       | Yes           | 12/12 | 10/10    | —        | —         | —          | 2/2     | —          | —           | 24/24   | Passing  |
| Coreutils  | `tac`        | Yes           | 12/12 | 12/12    | —        | —         | —          | —       | —          | —           | 24/24   | Passing  |
| Coreutils  | `tail`       | Yes           | 52/52 | 52/52    | —        | 4/4       | —          | —       | —          | —           | 108/108 | Passing  |
| Coreutils  | `tee`        | Yes           | 4/4   | 4/4      | —        | —         | —          | —       | —          | —           | 8/8     | Passing  |
| Coreutils  | `test`       | Yes           | 24/24 | 24/24    | —        | —         | —          | 2/2     | —          | —           | 50/50   | Passing  |
| Coreutils  | `timeout`    | Yes           | —     | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `touch`      | Yes           | 30/30 | 14/14    | —        | —         | —          | 2/2     | —          | —           | 46/46   | Passing  |
| Coreutils  | `tr`         | Yes           | 30/30 | 26/26    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `true`       | Yes           | 2/2   | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `truncate`   | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `tsort`      | Yes           | 18/18 | 18/18    | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| Coreutils  | `tty`        | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `uname`      | Yes           | 12/12 | 10/12    | —        | —         | —          | 2/2     | —          | —           | 24/26   | Failing  |
| Coreutils  | `unexpand`   | Yes           | 28/28 | 22/22    | —        | —         | —          | —       | —          | —           | 50/50   | Passing  |
| Coreutils  | `uniq`       | Yes           | 42/42 | 42/42    | —        | —         | —          | —       | —          | —           | 84/84   | Passing  |
| Coreutils  | `unlink`     | Yes           | 18/18 | 10/10    | —        | —         | —          | —       | —          | —           | 28/28   | Passing  |
| Coreutils  | `uptime`     | Yes           | —     | —        | —        | —         | 2/2        | 2/2     | —          | —           | 4/4     | Passing  |
| Coreutils  | `users`      | Yes           | 18/18 | —        | —        | —         | —          | 2/2     | —          | —           | 20/20   | Passing  |
| Coreutils  | `vdir`       | Yes           | 14/14 | 14/14    | —        | —         | —          | 2/2     | —          | —           | 30/30   | Passing  |
| Coreutils  | `wc`         | Yes           | 50/50 | 47/50    | —        | —         | —          | —       | —          | —           | 97/100  | Failing  |
| Coreutils  | `who`        | Yes           | 16/16 | —        | —        | —         | —          | 2/2     | —          | —           | 18/18   | Passing  |
| Coreutils  | `whoami`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `yes`        | Yes           | 12/12 | 12/12    | —        | —         | —          | —       | —          | —           | 24/24   | Passing  |
| Findutils  | `find`       | Yes           | 6/6   | —        | —        | —         | 42/42      | —       | —          | —           | 48/48   | Passing  |
| Findutils  | `locate`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Findutils  | `updatedb`   | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Findutils  | `xargs`      | Yes           | 4/4   | —        | —        | —         | 20/20      | —       | —          | —           | 24/24   | Passing  |
| Diffutils  | `cmp`        | Yes           | 38/38 | —        | —        | —         | 4/4        | —       | —          | —           | 42/42   | Passing  |
| Diffutils  | `diff`       | Yes           | 12/12 | —        | —        | —         | 6/6        | —       | —          | —           | 18/18   | Passing  |
| Diffutils  | `diff3`      | Yes           | —     | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| Diffutils  | `sdiff`      | Yes           | 14/14 | —        | —        | —         | 2/2        | —       | —          | —           | 16/16   | Passing  |
| Util-linux | `blockdev`   | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `cal`        | Yes           | —     | —        | —        | —         | 20/20      | —       | —          | —           | 20/20   | Passing  |
| Util-linux | `chcpu`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `ctrlaltdel` | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `dmesg`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `fdisk`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `fsfreeze`   | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `hexdump`    | Yes           | —     | —        | —        | —         | 24/24      | —       | —          | —           | 24/24   | Passing  |
| Util-linux | `kill`       | Yes           | 14/14 | —        | —        | —         | 6/14       | 2/2     | —          | —           | 22/30   | Failing  |
| Util-linux | `last`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `lsblk`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `lscpu`      | Yes           | —     | —        | —        | —         | 6/6        | 2/2     | —          | —           | 8/8     | Passing  |
| Util-linux | `lsipc`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `lslocks`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `lsmem`      | Yes           | —     | —        | —        | —         | 6/6        | 2/2     | —          | —           | 8/8     | Passing  |
| Util-linux | `lsns`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `mcookie`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `mesg`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `mount`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `mountpoint` | Yes           | —     | —        | —        | —         | 18/18      | —       | —          | —           | 18/18   | Passing  |
| Util-linux | `nologin`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `renice`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `rev`        | Yes           | —     | —        | —        | —         | 31/31      | —       | —          | —           | 31/31   | Passing  |
| Util-linux | `setpgid`    | Yes           | —     | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| Util-linux | `setsid`     | Yes           | —     | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| Util-linux | `umount`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `uuidgen`    | Yes           | —     | —        | —        | —         | 18/18      | 2/2     | —          | —           | 20/20   | Passing  |
| Procps     | `free`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `hugetop`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `kill`       | Yes           | 14/14 | —        | —        | —         | 6/14       | 2/2     | —          | —           | 22/30   | Failing  |
| Procps     | `pgrep`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pidof`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pidwait`    | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pkill`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pmap`       | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `ps`         | Yes           | —     | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| Procps     | `pwdx`       | Yes           | —     | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| Procps     | `skill`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `slabtop`    | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `snice`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `sysctl`     | Yes           | —     | —        | —        | —         | 14/14      | —       | —          | —           | 14/14   | Passing  |
| Procps     | `tload`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `top`        | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `uptime`     | Yes           | —     | —        | —        | —         | 2/2        | 2/2     | —          | —           | 4/4     | Passing  |
| Procps     | `vmstat`     | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `w`          | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `watch`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Sed        | `sed`        | Yes           | 6/6   | —        | —        | —         | 44/44      | —       | —          | —           | 50/50   | Passing  |
| Tar        | `tar`        | Yes           | —     | —        | —        | —         | 10/10      | —       | —          | —           | 10/10   | Passing  |
| Acl        | `chacl`      | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Acl        | `getfacl`    | Yes           | —     | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Acl        | `setfacl`    | Yes           | —     | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| Hostname   | `hostname`   | Yes           | —     | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Login      | `login`      | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Login      | `newgrp`     | Yes           | —     | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Login      | `su`         | Yes           | —     | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Grep       | `grep`       | Yes           | 98/98 | —        | —        | —         | —          | —       | —          | —           | 98/98   | Passing  |
