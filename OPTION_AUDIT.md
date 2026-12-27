<!-- SPDX-License-Identifier: Apache-2.0 -->
# Upstream option audit

[Linux comparison run](https://github.com/sielicki/lutils/actions/runs/52155936827) · [lutils baseline](https://github.com/sielicki/lutils/tree/7cf868636ba318d27ba8cc0aee1e30560e71f2cf) · [Fixtures and probe](tests/option_audit.py) · [JSON results](https://github.com/sielicki/lutils/actions/runs/52155936827/artifacts/17994952335)

**333 reproducible differences across 65 commands.** This audit exercised 622 deliberately selected invocations across 93 implemented commands. Each case combines arguments with a specific input. Short and long aliases, different files and several examples of the same underlying bug can each contribute a row. The sample targets likely gaps and cannot estimate overall compatibility.

| Outcome | Examples |
| --- | ---: |
| Matched all compared fields | 288 |
| Different exit status | 311 |
| Same status, different files or attributes | 4 |
| Same status, different stdout | 18 |
| Only stderr differed | 0 |
| Excluded from the comparison | 1 |

BusyBox rejected `patch -p1 -s` itself, so that invocation was excluded. The [run](https://github.com/sielicki/lutils/actions/runs/52155936827) compared the remaining 621 examples.

## Fix successful commands with incorrect results first

All 22 cases in this section exited zero on both sides.

| Command or option | What happened | Why it matters |
| --- | --- | --- |
| `cp -a`, `cp --preserve=all` | GNU preserved both the named-user access ACL and the `user.audit` attribute. lutils lost both. | An archive copy can change access to the file. [GNU archive mode](https://www.gnu.org/software/coreutils/manual/coreutils.pdf#page=120) attempts to carry extended attributes across. |
| `cp -p`, `cp --preserve=mode` | GNU preserved the ACL and omitted the ordinary user attribute. lutils omitted both. | A correct numeric mode alone cannot establish [permission preservation](https://www.gnu.org/s/coreutils/manual/coreutils.pdf#page=122). |
| `sed 's/match/\U&/g'` | The input line `match` became `Umatch` in lutils and `MATCH` in GNU sed. | [Replacement parsing](Lutils/Shared/Substitution.lean#L19-L49) treats the escape as a literal letter. [GNU sed](https://www.gnu.org/software/sed/manual/sed.pdf#page=13) starts uppercase conversion. |
| `cut -b1,3 --output-delimiter=,` on `a:b:c` | GNU and uutils printed `a,b`. lutils printed `ab`. Adjacent byte ranges and character ranges also failed. | [Only field mode uses the joiner](Lutils/Cut/Main.lean#L143-L159). Test separate, adjacent and overlapping ranges. |
| `du -sb tree` | Two hard links to one three-byte file contributed six bytes to the lutils total. GNU and uutils counted the file once. `du -b` and `--apparent-size` also omitted the subdirectory line in lutils. | [The traversal](Lutils/Du/Main.lean#L65-L84) sums every visit and prints one total per root. Track file identity and [honor summary selection](Lutils/Du/Main.lean#L15-L28). |
| `ls -1F`, `dir -1F`, `vdir -1F` | A mode-0755 file lost its trailing `*` indicator. `ls --indicator-style=classify` did the same. | [Classification](Lutils/Ls/Main.lean#L152-L158) gives every regular file an empty suffix. The [GNU indicator](https://gnu.org/software/coreutils/manual/coreutils.pdf#page=107) distinguishes executables. |
| `vdir -l src` | lutils printed a tab-separated link count, byte count, timestamp and name. | [The formatter](Lutils/Vdir/Main.lean#L8-L10) omits the mode, owner and group columns. |

The other stdout differences concern presentation. `install -Dv` omitted the directory creation message, `ps -p 1 -o pid=` dropped padding, and `head -v` and `tail -v` omitted quotes around the standard-input label. uutils agreed with lutils on both labels.

### What the existing checks miss

- The [copy tests](tests/command_cases/cp.py#L38-L52) and [package staging test](tests/nixpkgs_hooks.py#L34-L48) exercise archive copying, links, permissions and timestamps. The [shared snapshot](tests/reference.py#L113-L124) records ACLs but skips ordinary user attributes. Add a source with both, verify the destination bytes for each attribute, and include a destination with stale attributes. [Copy finalization](Lutils/Shared/Copy.lean#L130-L152) currently restores ownership, mode and timestamps. The [Lean xattr interface](Lutils/Shared/Xattr.lean#L7-L20) offers an existing starting point.
- The [existing `du -sb tree` case](tests/command_cases/du.py#L30-L32) uses a symlink. A hard link exercises an independent rule even with identical arguments.
- [`cp -f` and `--force`](Lutils/Cp/Main.lean#L64) are accepted without changing the copy policy. With a writable parent directory and an existing mode-0444 destination, GNU replaced the destination and lutils reported permission denied. Both spellings appear in the exit status table.

## Build and scripting gaps

| Task | Examples to reproduce | What to implement or test |
| --- | --- | --- |
| Unpack source archives | `tar -xf a.tar --strip-components=1`, `--exclude='*.log'`, `--no-same-owner`, `tar -tf a.tar -T members` | [Tar options](Lutils/Tar/Options.lean#L165-L223) restrict wildcard selection and transforms to creation. Test extracted paths, contents, symlinks and traversal checks after stripping or transforming names. |
| Apply patches and write files | `patch -p1`, `unzip -q z.zip`, `gzip -k src` | [Patch](Lutils/Patch/Main.lean#L16-L25) requires a dry run. [Unzip](Lutils/Unzip/Main.lean#L83-L96) supports printing or testing members. [Compression filters](Lutils/Shared/FilterCommand.lean#L20-L55) require stdout or test mode for named inputs. Test for actual writes and retention of the original on failure. |
| Stage a package | `cp --parents lib/a out`, `cp --remove-destination src dst`, `install -C src dst`, `chmod --reference=src dst` | [Copy flags](Lutils/Cp/Main.lean#L24-L68) and [install flags](Lutils/Install/Main.lean#L35-L38) lack several copy policies. Verify hard-link identity after removal and unchanged mtime when identical content is installed. |
| Select and batch files | `find tree -name a2 -print -quit`, `-newermt`, `-samefile`, `xargs -a args`, `-L1`, `-E STOP`, `-s 40` | Exercise [find expressions](Lutils/Find/Main.lean#L24-L70) with effects after the first match. Record child argument vectors for [xargs](Lutils/Xargs/Main.lean#L173-L232) to distinguish batching from simple concatenation. |
| Select versions and units | `sort -V`, `sort -h`, `sort -g` | [The parser](Lutils/Sort/Main.lean#L338-L376) explicitly rejects these [GNU sort modes](https://www.gnu.org/s/coreutils/manual/coreutils.pdf#page=65). Check key-specific modes, ties, reversed order and stability. |
| Search and transform streams | `grep -A1`, `-B 1`, `-C1`, `--color=never`, `sed -f script`, `sed -z` | [Grep](Lutils/Grep/Main.lean#L203-L310) needs [context handling](https://www.gnu.org/s/grep/manual/grep.pdf#page=9) including merged windows. [Sed](Lutils/Sed/Main.lean#L292-L326) lacks [script files and NUL records](https://www.gnu.org/software/sed/manual/sed.pdf#page=9). |
| Run small programs | `awk -v v=ok 'BEGIN {print v}'`, `awk '{s += $2} END {print s}'` | [Awk](Lutils/Awk/Main.lean#L18-L69) parses a single print action with a limited set of selectors. Test variables, arithmetic, conditions and end-of-input actions separately. |
| Create or resize files | `dd conv=notrunc`, `dd seek=1`, `truncate -s +2`, `truncate -s 1K`, `split -d -l 2` | [dd](Lutils/Dd/Main.lean#L22-L38) supports a small operand set and opens new files exclusively. [truncate](Lutils/Truncate/Main.lean#L18-L48) requires a separate absolute byte count. [split](Lutils/Split/Main.lean#L49-L67) supports byte and line counts with alphabetic suffixes. |
| Inspect files | `ls -l src`, `stat --printf='%a %s\n' src` | [Long listings](Lutils/Ls/Main.lean#L132-L144) still report a missing metadata interface. [Stat](Lutils/Stat/Main.lean#L21-L47) lacks permission directives. [FileStat](Lutils/Shared/FileStat.lean#L6-L33) already exposes mode, owner and group to Lean. |

## Further leads from source review

- [`tail -f` and `--follow`](Lutils/Shared/HeadTail.lean#L120-L146) explicitly fail. Test with a bounded producer that appends data after startup.
- [`diff`](Lutils/Diff/Main.lean#L45-L91) trims a common prefix and suffix, then emits a single changed region. Two edits separated by many unchanged lines are a useful multi-hunk test. The [parser](Lutils/Diff/Main.lean#L200-L205) accepts `--label`. In the audit `-u` alone worked, while adding `-L` failed.
- [`sort -m` and `--merge`](Lutils/Sort/Main.lean#L317-L358) leave the options unchanged. The comparison uses pre-sorted files. A match here cannot demonstrate streaming or bounded memory.
- [`chown`](Lutils/Chown/Main.lean#L19-L24) rejects options before `--`, including `-R`, `-h` and `--reference`. An unprivileged fixture can test owner and group selection with the caller's own IDs.
- [`find -printf`](Lutils/Find/Actions.lean#L28-L52) has a short list of format directives. Try `%u:%g` for owner and group or `%y` for type.
- [`grep -P`](Lutils/Grep/Perl.lean#L108-L118) restricts lookaround to literal text. A test such as `grep -Po 'x(?=[0-9])'` on `x1` would distinguish this from character class support in ordinary patterns.

Unmeasured limitations do not contribute to the comparison counts.

## How to interpret the results

The [reference resolver](tests/reference.py#L49-L83) selects Nix-provided GNU tools, BusyBox, util-linux, procps or acl. Each ordinary case runs in a fresh directory in the C locale. The [harness](tests/reference.py#L85-L125) compares status, normalized stdout and stderr, file contents, types, permissions, ownership, link relationships, POSIX ACLs and selected modification times. A [dedicated copy fixture](tests/option_audit.py#L26-L73) checks the destination against a source with both a `user.audit` attribute and a named-user access ACL.

Differences count only when the reference exits with the expected status and both programs repeat their results. An expected status can be 1 for a comparison or unsuccessful search. A different status may reflect a rejected option, a missing operation or a runtime error. In 175 cases where lutils differed from GNU, uutils agreed with GNU. That cross-check covers eligible coreutils cases only.

For 331 differences, the [reference corpus](tests/corpus.py) lacks that exact command and argument list. This is a narrow comparison. Other tests may exercise the same behavior with different spellings or fixtures. The [differential baseline](tests/differential-gaps.txt) already tracks examples including adjacent ranges in `cut` and missing sort modes. The [regular status report](tests/STATUS.md) covers a different set of inputs.

The probe runs only on manual dispatch on the audit branch. It records differences without changing the existing CI gate. The JSON artifact includes shortened output previews for mismatches. The probe source defines the fixtures. To rerun via GitHub Actions or download the original results while retained, use the respective command below.

```sh
gh workflow run ci.yml --ref audit/upstream-options
gh run download 52155936827 --name option-audit
```

## All differing invocations

The argument lists below are relative to the [isolated fixtures](tests/option_audit.py#L76-L366). A failing combination does not establish that every flag in it is unsupported.

### Successful exits with different results

| Utility | Reference | Cases | Arguments |
| --- | --- | ---: | --- |
| `cp` | GNU | 4 | `-a src dst` (ACL and user attribute)<br>`-p src dst` (ACL and user attribute)<br>`--preserve=mode src dst` (ACL and user attribute)<br>`--preserve=all src dst` (ACL and user attribute) |
| `cut` | GNU | 3 | `-b1-2,3-4 --output-delimiter=:`<br>`-b1,3 --output-delimiter=,`<br>`-c1-2,3-4 --output-delimiter=,` |
| `dir` | GNU | 1 | `-1F src` |
| `du` | GNU | 4 | `-b tree`<br>`-sb tree`<br>`--apparent-size tree`<br>`-s tree` |
| `head` | GNU | 1 | `-v -n1` |
| `install` | GNU | 1 | `-Dv src sub/new` |
| `ls` | GNU | 3 | `-1F src`<br>`-1F bin`<br>`-1 --indicator-style=classify bin` |
| `ps` | procps | 1 | `-p 1 -o pid=` |
| `sed` | GNU | 1 | `'s/match/\U&/g'` |
| `tail` | GNU | 1 | `-v -n1` |
| `vdir` | GNU | 2 | `-l src`<br>`-1F src` |

### Different exit statuses

| Utility | Reference | Cases | Arguments |
| --- | --- | ---: | --- |
| `awk` | BusyBox | 8 | `-v v=ok 'BEGIN {print v}'`<br>`'{s += $2} END {print s}'`<br>`'/abc/ {print toupper($1)}'`<br>`'{printf "%03d\n", NR}'`<br>`'BEGIN {print 1+2}'`<br>`'BEGIN {print length("abc")}'`<br>`'NR>1 {print $1}'`<br>`'{gsub(/a/,"A"); print}'` |
| `bc` | BusyBox | 1 | `-l` |
| `bzip2` | BusyBox | 2 | `-k src`<br>`src` |
| `cal` | util-linux | 5 | `-j 2 2024`<br>`-3 2 2024`<br>`-y 2024`<br>`--week 2 2024`<br>`--iso 2 2024` |
| `chmod` | GNU | 4 | `--reference=src dst`<br>`-v 600 dst`<br>`-c 600 dst`<br>`--changes +x dst` |
| `cksum` | GNU | 1 | `--raw -a sha256` |
| `cp` | GNU | 13 | `--update=none src dst`<br>`-b src dst`<br>`--backup=numbered src dst`<br>`-b -S .bak src dst`<br>`--attributes-only src out`<br>`--sparse=always src out`<br>`-s src out`<br>`--parents lib/a out`<br>`--remove-destination src dst`<br>`-f src dst`<br>`--force src dst`<br>`--update=older src dst`<br>`--preserve=xattr src dst` (ACL and user attribute) |
| `csplit` | GNU | 3 | `-s -f part -b '%03d' - 2`<br>`-s -z - 1`<br>`-s --suppress-matched - 2` |
| `date` | GNU | 5 | `-u -d @0 -R`<br>`-u -d @0 --rfc-3339=seconds`<br>`-u -d '2020-01-01 +1 day' +%F`<br>`-u -r src +%s`<br>`-u -f dates +%F` |
| `dd` | GNU | 6 | `if=src of=dst conv=notrunc status=none`<br>`if=src of=dst seek=1 bs=1 status=none`<br>`if=src of=dst conv=sync bs=8 status=none`<br>`if=src of=dst bs=1K status=none`<br>`if=src of=dst ibs=1 obs=2 status=none`<br>`if=src of=dst iflag=fullblock status=none` |
| `diff` | GNU | 17 | `-u -L a -L b a b`<br>`-U0 -L a -L b a b`<br>`-c -L a -L b a b`<br>`-y -W40 a b`<br>`--color=never a b`<br>`-e a b`<br>`-n a b`<br>`--unchanged-line-format='' --old-line-format='-%L' --new-line-format='+%L' a b`<br>`-U0 a b`<br>`-c a b`<br>`-y a b`<br>`-L left -L right a b`<br>`-I 'ba.' a b`<br>`-w a b`<br>`-Z a b`<br>`-B a b`<br>`-r -x '*.log' d1 d2` |
| `diff3` | GNU | 2 | `-e a b c`<br>`-x a b c` |
| `dir` | GNU | 3 | `-l src`<br>`-1L link`<br>`-1 --color=never src` |
| `du` | GNU | 10 | `-ab tree`<br>`-b -d 1 tree`<br>`-b --max-depth=0 tree`<br>`-sb --exclude='*.log' tree`<br>`-b -c tree/a2 tree/a10`<br>`-s -B1 tree`<br>`-0 -b tree/a2`<br>`-sh tree/a2`<br>`-x -s tree`<br>`-bls tree` |
| `env` | GNU | 4 | `-i -0 A=a B=b`<br>`-i -S '/usr/bin/printf %s hello'`<br>`-i --chdir=dir /bin/sh -c 'pwd'`<br>`-i -v A=b` |
| `expr` | GNU | 3 | `substr abcd 2 2`<br>`index abcd d`<br>`match abc 'a.*'` |
| `factor` | GNU | 2 | `-h 12`<br>`--exponents 12` |
| `find` | GNU | 9 | `tree -name a2 -fprint list`<br>`tree -name a2 -fprint0 list`<br>`tree -name a2 -fprintf list '%P\n'`<br>`tree -name a2 -quit`<br>`tree -name a2 -newermt 2000-01-01`<br>`tree -name a2 -samefile tree/a2`<br>`-O2 tree -name a2`<br>`-files0-from roots -name a2`<br>`tree -name a2 -print -quit` |
| `fmt` | GNU | 5 | `-s -w 12`<br>`-u -w 12`<br>`-c -w 12`<br>`-t -w 12`<br>`-p '> ' -w 12` |
| `fold` | GNU | 2 | `-sw 8`<br>`--spaces --width=8` |
| `getfacl` | acl | 2 | `-cn src`<br>`-c -d src` |
| `getopt` | BusyBox | 1 | `-o a -l all -- --all` |
| `grep` | GNU | 19 | `-A1 match`<br>`-B 1 match`<br>`-C1 match`<br>`--context=1 match`<br>`-nC1 --group-separator=SEP match`<br>`-C1 --no-group-separator match`<br>`-H --label=pipe match`<br>`--line-buffered match`<br>`--color=never match`<br>`--color=always match`<br>`-Tn match`<br>`-I match`<br>`-a match`<br>`--binary-files=text match`<br>`-rh --exclude-from=ignore data tree`<br>`-h -d skip data tree tree/sub/z.log`<br>`--after-context=1 match`<br>`--before-context=1 match`<br>`-1 match` |
| `gzip` | BusyBox | 2 | `-k src`<br>`src` |
| `head` | GNU | 1 | `-zv -n1` |
| `hexdump` | util-linux | 3 | `-s 1 -n 2 -C input`<br>`-d`<br>`-e '1/1 "%02x"'` |
| `install` | GNU | 3 | `-C src dst`<br>`-b src dst`<br>`--compare src dst` |
| `join` | GNU | 6 | `-a1 a b`<br>`-v2 a b`<br>`-a1 -a2 -e X -o auto a b`<br>`--header a b`<br>`--nocheck-order a b`<br>`-o 1.2,2.2 a b` |
| `ln` | GNU | 2 | `-b src dst`<br>`-f --backup=numbered src dst` |
| `ls` | GNU | 11 | `-1v tree`<br>`-1X tree`<br>`-1B tree`<br>`-1 --hide='a*' tree`<br>`-1 --ignore='a*' tree`<br>`-1 --group-directories-first tree`<br>`-1 --quoting-style=shell-always tree`<br>`--zero tree`<br>`-l src`<br>`-1L link`<br>`-1 --color=never src` |
| `mkdir` | GNU | 2 | `-vp a/b`<br>`-m u=rwx,go= tree` |
| `mkfifo` | GNU | 2 | `--mode=640 pipe`<br>`-m u=rw,g=r pipe` |
| `mv` | GNU | 6 | `--update=none src dst`<br>`-b src dst`<br>`--backup=numbered src dst`<br>`-b -S .bak src dst`<br>`--exchange -T src dst`<br>`--no-copy src dst` |
| `nl` | GNU | 2 | `-n rz -w4`<br>`-bpalpha` |
| `numfmt` | GNU | 4 | `--format='%8f'`<br>`--to=si --round=down`<br>`--from=iec`<br>`--from=auto --to=si` |
| `od` | GNU | 3 | `--endian=big -An -tu2`<br>`-w4 -Ax -tc`<br>`-j1 -N3 -An -tu1` |
| `patch` | BusyBox | 3 | `-p1`<br>`-p1 -N`<br>`-p1 -f` |
| `pgrep` | procps | 2 | `-F pidfile -f .`<br>`--pidfile=pidfile -f .` |
| `pr` | GNU | 5 | `-T -2 -a -w40`<br>`-T -n`<br>`-T -d`<br>`-T -o 4`<br>`-T -s, -2` |
| `printf` | GNU | 5 | `'%q\n' 'a b'`<br>`'%08x' 17`<br>`'%.3f' 1.25`<br>`'%q' 'some text'`<br>`'%d' 0x2a` |
| `ps` | procps | 3 | `--no-headers -p 1 -o pid`<br>`--pid 1 -o pid=`<br>`-p 1 -o pid=ID` |
| `readlink` | GNU | 2 | `-n link`<br>`-v link` |
| `realpath` | GNU | 2 | `-L tree/link/..`<br>`-P tree/link/..` |
| `rev` | util-linux | 2 | `-0`<br>`--zero` |
| `rm` | GNU | 3 | `--interactive=never dst`<br>`--one-file-system -r dir`<br>`--preserve-root=all -r dir` |
| `rmdir` | GNU | 1 | `-pv a/b` |
| `sed` | GNU | 17 | `-n '1~2p'`<br>`-n '2Q; p'`<br>`'s/match/YES/2'`<br>`'y/oe/OE/'`<br>`'N;s/\n/:/'`<br>`'1h;2G'`<br>`'/match/b;d'`<br>`-u 's/one/two/'`<br>`--sandbox 's/one/two/'`<br>`--posix 's/one/two/'`<br>`-z 's/^/x/'`<br>`--null-data 's/^/x/'`<br>`-s -n '1p' a b`<br>`-f script a`<br>`-n '$='`<br>`'s/match/x/I'`<br>`'s/match/ok/;t;d'` |
| `setfacl` | acl | 5 | `--test -m u:12345:r-- src`<br>`-b src`<br>`-n -m u:12345:rw-,m::rw- src`<br>`-m d:u::rwx sub`<br>`-k sub` |
| `sort` | GNU | 17 | `-V`<br>`--version-sort`<br>`--sort=version`<br>`-h`<br>`--human-numeric-sort`<br>`--sort=human-numeric`<br>`-g`<br>`--general-numeric-sort`<br>`--parallel=2`<br>`-S 1M`<br>`--buffer-size=1M`<br>`-T .`<br>`--sort=numeric`<br>`--files0-from=names`<br>`-k2,2V`<br>`-k2,2h`<br>`-k2,2g` |
| `split` | GNU | 9 | `-d -l 2`<br>`-l2 --numeric-suffixes=7`<br>`-l2 --additional-suffix=.txt`<br>`-n 2`<br>`-n l/2`<br>`-n r/2`<br>`-C 10`<br>`-t : -l1`<br>`-x -l1` |
| `stat` | GNU | 2 | `--printf='%a %s\n' src`<br>`-c '%N' symlink` |
| `sysctl` | procps | 1 | `-e missing.option` |
| `tac` | GNU | 3 | `-b -s ,`<br>`-r -s '[,:]'`<br>`--separator=,` |
| `tail` | GNU | 1 | `-zv -n1` |
| `tar` | GNU tar | 21 | `-xf a.tar --strip-components=1`<br>`-xf a.tar --exclude='*.log'`<br>`-xf a.tar --no-same-owner`<br>`-xf a.tar --no-same-permissions`<br>`-xf a.tar --delay-directory-restore`<br>`-xf a.tar --touch`<br>`-tf a.tar --wildcards '*.log'`<br>`-tf a.tar --exclude-from=ignore`<br>`-tf a.tar -T members`<br>`-xf a.tar --one-top-level=out`<br>`-xf a.tar --transform='s/^pkg/root/'`<br>`--skip-old-files -xf a.tar`<br>`--overwrite -xf a.tar`<br>`-xf a.tar --strip=1`<br>`-xf a.tar --no-overwrite-dir`<br>`-xf a.tar --keep-old-files`<br>`-xf a.tar -p`<br>`-xf a.tar --no-recursion`<br>`-xf a.tar --no-anchored --exclude=skip.log`<br>`-xf a.tar --wildcards 'pkg/*'`<br>`-xf a.tar --show-transformed-names` |
| `tee` | GNU | 2 | `--output-error=exit dst`<br>`-p dst` |
| `test` | GNU | 3 | `src -ef alias`<br>`-O src`<br>`-G src` |
| `touch` | GNU | 2 | `--time=atime dst`<br>`-h -d @946684800 link` |
| `truncate` | GNU | 11 | `-s +2 dst`<br>`-s -1 dst`<br>`-r src dst`<br>`--reference=src dst`<br>`-s '<2' dst`<br>`-s '%3' dst`<br>`--io-blocks -s 1 dst`<br>`--size=2 dst`<br>`-s2 dst`<br>`-s 1K dst`<br>`-s 2 -- dst` |
| `unzip` | BusyBox | 2 | `-l z.zip`<br>`-q z.zip` |
| `vdir` | GNU | 2 | `-1L link`<br>`-1 --color=never src` |
| `wc` | GNU | 1 | `--files0-from=names` |
| `xargs` | GNU | 9 | `-L1 printf '<%s>'`<br>`-E STOP printf '<%s>'`<br>`-s 40 printf '<%s>'`<br>`-t printf '<%s>'`<br>`-a args printf '<%s>'`<br>`--max-lines=1 printf '<%s>'`<br>`--eof=STOP printf '<%s>'`<br>`--arg-file=args printf '<%s>'`<br>`--max-chars=50 printf '<%s>'` |
| `xxd` | BusyBox | 1 | `-i` |
