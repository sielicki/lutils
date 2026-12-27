<!-- SPDX-License-Identifier: Apache-2.0 -->

# Upstream option audit after the compatibility changes

[Original audit](https://github.com/sielicki/lutils/blob/b8b6ae4/OPTION_AUDIT.md) · [Tested main](https://github.com/sielicki/lutils/tree/aebb383397c5dbca4291e79c47d281119823c836) · [Replay](https://github.com/sielicki/lutils/actions/runs/52177141457) · [Results JSON](https://github.com/sielicki/lutils/actions/runs/52177141457/artifacts/18003725006) · [Cases](tests/option_audit.py)

**312 of the 333 original differences now match** across 63 commands, including all 22 cases that had returned the same exit status with different output or file effects. 21 differences remain from the original set. All 288 previous matches passed again.

These 622 examples target suspected gaps in 93 commands. Counts include aliases and repeated invocations with different files. They do not estimate whole-command compatibility.

| Outcome | Before | After |
| --- | ---: | ---: |
| Exact match | 288 | 600 |
| Different exit status | 311 | 17 |
| Terminated by a signal | 0 | 0 |
| Same status, different stdout | 18 | 0 |
| Same status, different files or attributes | 4 | 4 |
| Only stderr differed | 0 | 0 |
| Excluded | 1 | 1 |

Four invocations now write compressed files successfully but produce different bytes from BusyBox. The [independent decoder checks](tests/applets/check_filter_files.py) verify that gzip and bzip2 output round-trips to the input. These checks passed in [CI](https://github.com/sielicki/lutils/actions/runs/52164406884). The table retains the original byte comparison.

The one excluded invocation, `patch -p1 -s`, failed in the BusyBox reference itself.

## Remaining differences

### Different status

| Utility | Reference | Cases | Arguments |
| --- | --- | ---: | --- |
| `cp` | GNU | 4 | `--attributes-only src out`<br>`--sparse=always src out`<br>`-s src out`<br>`--parents lib/a out` |
| `grep` | GNU | 2 | `--color=always match`<br>`-Tn match` |
| `mv` | GNU | 1 | `--exchange -T src dst` |
| `sed` | GNU | 3 | `'N;s/\n/:/'`<br>`--sandbox 's/one/two/'`<br>`--posix 's/one/two/'` |
| `sort` | GNU | 4 | `--parallel=2`<br>`-S 1M`<br>`--buffer-size=1M`<br>`-T .` |
| `tar` | GNU tar | 3 | `--skip-old-files -xf a.tar`<br>`--overwrite -xf a.tar`<br>`-xf a.tar --keep-old-files` |

### Same status

| Utility | Reference | Cases | Arguments |
| --- | --- | ---: | --- |
| `bzip2` | BusyBox | 2 | `-k src`<br>`src` |
| `gzip` | BusyBox | 2 | `-k src`<br>`src` |

### Excluded

| Utility | Reference | Cases | Arguments |
| --- | --- | ---: | --- |
| `patch` | BusyBox | 1 | `-p1 -s` |

## Method

GitHub Actions replayed the original inputs and compared exit status, stdout, stderr and fixture snapshots against GNU, BusyBox, util-linux, procps and ACL tools. The five additional `cp` probes inspect both the access ACL and a user attribute. The comparison pairs identical arguments in fixture order. Mismatches must repeat on both sides to count. Inspect the raw results for exact diagnostics and file differences.

## Merged pull requests

[awk #626](https://github.com/sielicki/lutils/pull/626) · [awk-proof #666](https://github.com/sielicki/lutils/pull/666) · [awk-regex #658](https://github.com/sielicki/lutils/pull/658) · [bc #632](https://github.com/sielicki/lutils/pull/632) · [cal #642](https://github.com/sielicki/lutils/pull/642) · [chmod #608](https://github.com/sielicki/lutils/pull/608) · [cksum #649](https://github.com/sielicki/lutils/pull/649) · [cp #624](https://github.com/sielicki/lutils/pull/624) · [cp-policy #671](https://github.com/sielicki/lutils/pull/671) · [csplit #650](https://github.com/sielicki/lutils/pull/650) · [cut #600](https://github.com/sielicki/lutils/pull/600) · [date #617](https://github.com/sielicki/lutils/pull/617) · [dd #613](https://github.com/sielicki/lutils/pull/613) · [descriptor-read #669](https://github.com/sielicki/lutils/pull/669) · [diff #618](https://github.com/sielicki/lutils/pull/618) · [diff-formats #668](https://github.com/sielicki/lutils/pull/668) · [diff3 #648](https://github.com/sielicki/lutils/pull/648) · [du #599](https://github.com/sielicki/lutils/pull/599) · [env #640](https://github.com/sielicki/lutils/pull/640) · [expr #641](https://github.com/sielicki/lutils/pull/641) · [factor #598](https://github.com/sielicki/lutils/pull/598) · [find #633](https://github.com/sielicki/lutils/pull/633) · [fmt #636](https://github.com/sielicki/lutils/pull/636) · [fold #629](https://github.com/sielicki/lutils/pull/629) · [getfacl #637](https://github.com/sielicki/lutils/pull/637) · [getopt #625](https://github.com/sielicki/lutils/pull/625) · [grep #616](https://github.com/sielicki/lutils/pull/616) · [grep-input #664](https://github.com/sielicki/lutils/pull/664) · [gzip #614](https://github.com/sielicki/lutils/pull/614) · [head #635](https://github.com/sielicki/lutils/pull/635) · [hexdump #653](https://github.com/sielicki/lutils/pull/653) · [install #655](https://github.com/sielicki/lutils/pull/655) · [join #622](https://github.com/sielicki/lutils/pull/622) · [ln #656](https://github.com/sielicki/lutils/pull/656) · [ls #645](https://github.com/sielicki/lutils/pull/645) · [ls-version #667](https://github.com/sielicki/lutils/pull/667) · [lsns-reference #663](https://github.com/sielicki/lutils/pull/663) · [mkdir #619](https://github.com/sielicki/lutils/pull/619) · [mkfifo #627](https://github.com/sielicki/lutils/pull/627) · [mv #652](https://github.com/sielicki/lutils/pull/652) · [nl #609](https://github.com/sielicki/lutils/pull/609) · [numfmt #651](https://github.com/sielicki/lutils/pull/651) · [od #644](https://github.com/sielicki/lutils/pull/644) · [patch #602](https://github.com/sielicki/lutils/pull/602) · [patch-forward #662](https://github.com/sielicki/lutils/pull/662) · [pgrep #623](https://github.com/sielicki/lutils/pull/623) · [pr #654](https://github.com/sielicki/lutils/pull/654) · [printf #601](https://github.com/sielicki/lutils/pull/601) · [ps #611](https://github.com/sielicki/lutils/pull/611) · [readlink #630](https://github.com/sielicki/lutils/pull/630) · [realpath #605](https://github.com/sielicki/lutils/pull/605) · [rev #612](https://github.com/sielicki/lutils/pull/612) · [rev-proof #659](https://github.com/sielicki/lutils/pull/659) · [rm #634](https://github.com/sielicki/lutils/pull/634) · [rmdir #621](https://github.com/sielicki/lutils/pull/621) · [sed #603](https://github.com/sielicki/lutils/pull/603) · [sed-commands #660](https://github.com/sielicki/lutils/pull/660) · [sed-input #657](https://github.com/sielicki/lutils/pull/657) · [setfacl #638](https://github.com/sielicki/lutils/pull/638) · [sort #620](https://github.com/sielicki/lutils/pull/620) · [sort-input #661](https://github.com/sielicki/lutils/pull/661) · [split #631](https://github.com/sielicki/lutils/pull/631) · [stat #607](https://github.com/sielicki/lutils/pull/607) · [stdbuf-cache #670](https://github.com/sielicki/lutils/pull/670) · [sysctl #606](https://github.com/sielicki/lutils/pull/606) · [tac #646](https://github.com/sielicki/lutils/pull/646) · [tar #615](https://github.com/sielicki/lutils/pull/615) · [tar-metadata #665](https://github.com/sielicki/lutils/pull/665) · [tee #639](https://github.com/sielicki/lutils/pull/639) · [test #596](https://github.com/sielicki/lutils/pull/596) · [touch #597](https://github.com/sielicki/lutils/pull/597) · [truncate #604](https://github.com/sielicki/lutils/pull/604) · [unzip #610](https://github.com/sielicki/lutils/pull/610) · [wc #647](https://github.com/sielicki/lutils/pull/647) · [xargs #628](https://github.com/sielicki/lutils/pull/628) · [xxd #643](https://github.com/sielicki/lutils/pull/643)
