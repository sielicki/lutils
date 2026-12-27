<!-- SPDX-License-Identifier: Apache-2.0 -->
# Conformance and performance testing

## Pull request checks

[GitHub Actions](../.github/workflows/ci.yml) runs the Python harness tests
and builds separate Linux executables with Bazel and the release Lean SDK.
It runs all four GNU suites, the imported uutils cases and every
corpus case, including those for partly implemented commands. The Actions
summary counts distinct reference inputs per utility across providers and
locales. The table excludes standalone checks, GNU Perl suites and imported
uutils tests.

[Known differences](known-failures.txt) record the source, utility, case,
locale and differing fields. CI executes these cases and logs the differences.
A new mismatch, a change in the affected fields or a stale entry fails CI.
Remove the entry when fixing a case. Timeouts, signals and broken references
always fail. The unfiltered CLI run is strict unless passed
`--known-failures tests/known-failures.txt`.

The README tracks planned commands alongside implemented ones. Only names
marked `Yes` receive baseline cases and require executables. CI checks
that the implemented names, built commands and tested commands match.
The full report includes the `No` rows as untested.

For a BusyBox-only applet, add `tests/command_cases/NAME.py` with
`CASES = [busybox("NAME", "case-name", ("arg",), stdin=b"input")]` using
`from command_cases import busybox`. The helper compares the same fixtures
in both locales against `$LUTILS_BUSYBOX_BIN/busybox NAME` without putting
BusyBox tools on PATH. An unavailable reference fails the check.
For optional applets absent from the Nix build use explicit expected bytes
and add a focused test for status, errors and any filesystem effects.

Each implemented command has a Bazel test for its reference matrix. On Linux run

```sh
nix develop --command bazel test //:basenc_test --test_output=all
nix develop --command bazel test //:corpus_tests --local_test_jobs=4
```

Use `//:bracket_test` for `[`. Each target depends on one standalone command
and its fixtures. The tests inherit the pinned reference paths from Nix.
Only a [list of deterministic commands](../bazel/tests.bzl) reuses results.
Tests involving live processes, accounts, clocks and other host state rerun.
The independent unfiltered check still audits coverage, runs the original
GNU and uutils suites and verifies the complete set of known differences.

For `uptime -s` and `uptime --since`, lutils must print the exact UTC boot
time from Linux `/proc/stat`. CI also runs procps, which can report the
following second. It logs that case and rejects any other discrepancy.

### Nixpkgs hook comparisons

Run `nix develop --command bazel test //:nixpkgs_hooks_test --test_output=all`
to exercise synthetic directory unpacking, archive copies, shebang rewriting,
Cargo executable discovery, [Go package discovery](https://github.com/NixOS/nixpkgs/blob/885ba4d038f10c3d17d7a92e8c3cc185b99c9158/pkgs/build-support/go/module.nix#L321-L334),
GCC library selection, strip deduplication and tar extraction.
The test invokes pinned GNU references and lutils by explicit path in separate
temporary directories. It checks the resulting trees, selected timestamps and
the exact files passed to helper commands. It does not run
package recipes, change PATH or build a Nix system.

### Source mutation checks

```sh
nix develop --command bazel test //:basenc_mutation --test_output=all
nix develop --command bazel test //:mutation_tests --test_output=all
```

Bazel compiles [eight deliberate edits](../bazel/mutations.bzl) to the
shared encoding command in separate test-only targets. Each variant reuses
the unchanged dependencies. The release binaries and sources stay untouched.
Each test first requires its regular binary to pass the entire reference
matrix with no known differences. It then reports the first case to detect
each variant or fails if any survive. A timeout, crash or broken reference
fails the check. The score covers only these named edits.

### Adding reference cases

To expand a command's reference coverage, add `tests/command_cases/NAME.py`
(use `bracket.py` for `[`). Define a nonempty `CASES` list of `corpus.Case`
objects. The loader adds these after baseline selection, so a new test
preserves the command's original input. For example, the following runs one
input against both GNU and uutils before the locale expansion.

```python
from command_cases import coreutils

CASES = coreutils("split", "partial", ("-b", "2"), stdin=b"a\x00b")
```

Use `Case("behavior", ..., reference="util-linux")` for a util-linux reference.
Check the workflow summary for distinct inputs and the full report for results.

For behavior outside the reference corpus, add a standalone Python script named
`tests/applets/check_*.py`. CI discovers these after building, passes each
script an absolute path as its first argument and runs up to four scripts
concurrently. For these scripts only, a temporary driver accepts the existing
`driver APPLET ARGS...` invocation and execs the selected binary. The reference
corpus, differential checks and benchmarks invoke each binary directly.
Use fresh temporary directories for filesystem tests.
Keep the shared workflow unchanged when adding a smoke script.

Bazel restores cached actions and pinned downloads from the main branch.
CI checks a single-command build, all executable identities, a no-op rebuild
and the effect of changing one applet. The optional [Build times workflow](../.github/workflows/build-times.yml)
measures clean, no-op and incremental Bazel builds on a fresh runner.
The reference tests run on every PR update with up to four parallel workers.
Each case gets its own temporary directory.

To refresh the full reference report
without building locally, run the CI workflow manually on GitHub and download
the `utility-status` artifact. CI also generates it for PRs changing the README
or the report generator unless the PR already updates `tests/STATUS.md`.
The report includes known differences in its failing counts.

## Full conformance run

Run the test environment and the conformance runner:

```sh
nix develop --command python3 tests/conformance.py
```

The runner builds `//:applets`, runs four original GNU Perl suites and 41 cases
ported from uutils Rust tests, then compares a reference-backed corpus against
GNU, uutils, and other utility families. It also runs literal cases and
fixture files from NetBSD and FreeBSD tests. A nonzero exit is expected while
applets are incomplete; the summary reports passing and failing cases by
source. Use `--source gnu`, `uutils`, `netbsd`, `freebsd`, `behavior`, or `basic`
and repeat `--util NAME` to narrow the run.
Reference-backed corpus cases run under both `C` and `C.UTF-8` by default;
each run compares the reference and `lutils` in the same locale. Repeat
`--locale NAME` to choose the locales to exercise. Literal upstream
expectations, ported uutils cases, and GNU Perl suites run in `C`.
`--source legacy` runs only the original GNU suites and uutils cases.
`--no-build` uses the existing `bazel-bin/bin` directory. Pass `--bin PATH` to
select another directory of standalone commands.
The focused script runner accepts the same flag. For `tests/head_pipe.py`,
set `LUTILS_BIN` to that path.

[`basic_cases.py`](basic_cases.py) supplies a baseline case for every utility
without another corpus case. These use safe stdin transforms, temporary file
operations, read-only commands, or utility-specific argument validation.
[`implemented_cases.py`](implemented_cases.py) adds harder cases for implemented
applets, including recursive file operations, symlinks, and stream boundaries.
[`family_cases.py`](family_cases.py) exercises findutils, diffutils, sed, tar,
ACLs, and selected util-linux and procps behavior. The latter cases run with
`--source behavior`. References for these families come from the Nix shell.
Adding a utility to the README without a case raises an error when loading the
corpus.
The runner compares the README and corpus with executable names in the build
directory. An untracked applet
fails the coverage check.
Some commands still implement only a subset of their options. For privileged
operations, baseline checks use safe validation paths. Tests that require real
mount changes or account changes need isolated fixtures.

Generate the full per-project status table with
`nix develop --command uv run tests/report.py --output tests/STATUS.md`.
The [current report](STATUS.md) includes every utility row from the project
README. The headline check count is an execution
count, not a compatibility percentage: GNU and uutils repeat many inputs, and
each GNU Perl suite counts as one check despite containing many assertions.

The [Nix test source definition](../nix/test-sources.nix) pins upstream files
by commit and hash and supplies them through `LUTILS_TEST_SOURCES`. The original
GNU Perl files run from that store path. The runner checks each ported uutils
and BSD case against its pinned source file. [`corpus.py`](corpus.py) assembles
all cases: each records the source family, applet, arguments, input bytes, and
filesystem fixtures. Reference cases compare exit status, stdout, stderr, and
the resulting file tree, including types, permissions, ownership, hard links,
symlinks, POSIX ACLs, and bytes. Runs use fresh temporary directories. Timeouts
fail rather than count as matching results; reference failures abort the run so
they cannot be reported as `lutils` failures. `sleep` and `timeout` cases also
check the child process elapsed time. BSD cases compare against
expectations from their source scripts. Reference binaries and upstream source
files are provided by Nix; upstream copies are not committed to this repository.

## Comparing GNU, uutils and lutils

CI runs [a separate sweep](sweep.py) over combinations of stream options and
byte inputs, filesystem commands with different destination types, and four
seeded mutations per eligible command and locale. Both `C` and `C.UTF-8` run.
The sweep uses fixed inputs and a fixed seed so the same PR can be retried.
The [status table](STATUS.md) counts the conformance corpus separately.

The sweep compares exit status, stdout, stderr and the resulting tree. If the
references disagree about a field, the Actions summary reports whether
lutils matches GNU, uutils or neither overall. Fields where both references
agree still count. For example, different diagnostics cannot mask a missing
file. A new consensus gap, changed set of affected fields, stale expectation,
crash or timeout fails CI. Remove resolved entries from
[`differential-gaps.txt`](differential-gaps.txt) in the fixing PR.

Download the `differential-results` artifact from Actions for the summary,
observed gaps and JSON inputs for every difference. Review a reproduction
before running it. Only replay trusted files, since they supply commands,
arguments, filenames and symlinks. To repeat a run with an existing binary,
or replay a single trusted input, use the Nix shell.

```sh
nix develop --command python3 tests/sweep.py --output /tmp/sweep --known tests/differential-gaps.txt
nix develop --command python3 tests/differential.py --no-build --replay /tmp/sweep/0016-sort.json
```

To isolate one command from the same sweep use `//:NAME_differential`.
The suite `//:differential_tests` covers the 30 commands in the sweep and
`//:grep_differential`. The latter compares `grep -P` against GNU grep on
every string of up to four bytes over `abA:`. It checks line selection,
case-insensitive whole lines, and the text and byte offset of each match.
A separate Linux check traces the loader while the standalone `grep -P`
matches a record containing invalid UTF-8 and rejects any libpcre load.

The three extra fuzz targets for `basenc`, `base32` and `base64` generate
binary inputs, vary wrapping and check both directions against GNU and
uutils. They also require an exact round trip. CI runs 54 iterations per
command with seed 42. The fuzz targets always rerun.

```sh
nix develop --command bazel test //:cat_differential --test_output=all
nix develop --command bazel test //:encoding_fuzz --test_output=all
nix develop --command bazel test //:basenc_fuzz --test_arg=--seed=123 --test_arg=--iterations=500
```

Look in `bazel-testlogs/NAME_fuzz/test.outputs/` or the failed run's
`bazel-reproductions` artifact for replay JSON. Unpack any output ZIP first.
Use `tests/differential.py --replay` as above. Original fuzz records require
three successful matching results and preserve the bytes expected from a
decode. A mismatch on an agreed field triggers the bounded reducer described
below. Reduced inputs can be invalid encodings, so replay checks only the
differential mismatch for those inputs.

For an independent mutation run with another seed, use these commands.

```sh
nix develop --command python3 tests/differential.py --seed 42 --iterations 100 --save-dir /tmp/lutils-repros
nix develop --command python3 tests/differential.py --replay /tmp/lutils-repros/seed-42-case-10-cat.json
```

The runner mutates bounded arguments, stdin, or file contents from safe corpus
seeds. It compares all three programs and applies the same field-by-field rule.
Saved JSON contains the complete input bytes and can be
replayed even if generation changes, including the locale used. `--util NAME`
and `--locale NAME` narrow the seed selection. Use `--seed` to repeat a run.

Add `--minimize` with `--save-dir` to try up to 48 deletions per mismatch
across stdin and file contents. The original JSON stays available. A smaller
reproduction also gets a `.min.json` file if it preserves the affected
fields, all exit statuses and whether GNU and uutils disagreed. The reducer
keeps arguments and paths fixed and skips timeouts.

Check the harness itself with `python3 -m unittest discover -s tests -p 'test_*.py'`.

Run performance comparisons in the same shell:

```sh
nix develop --command uv run tests/performance.py
```

The benchmark checks every warmup and measured output against GNU, including
the copied file for `cp`; invalid runs have no timing result. It rotates command
order to reduce cache bias, then reports median process time, median absolute
deviation, and effective workload MiB/s in a GitHub Markdown table. The script
uses inline `uv` metadata to install pandas and tabulate. The rate is
based on fixture or result size, not measured disk I/O. There is no performance
pass threshold. Use `--repeats` and `--size-mib` to change the sample count and
stream size; `--json-output PATH` saves raw samples and validation results.
Results include process startup and depend on the machine and Nix package
versions.

## Verification coverage

After building all applets, run `python3 tests/verification.py`. CI adds
the report to the run summary alongside conformance results. It indexes
top-level public `theorem` and `lemma` declarations on their own lines
under named namespaces in `Lutils/`. Private lemmas, generated declarations,
inline proofs, and declarations outside this convention are excluded.
The pinned Lean frontend must resolve every indexed name to a theorem
in the built modules. It reports transitive dependencies via `collectAxioms`.
An admission through `sorryAx` fails the check. Only `propext`,
`Classical.choice` and `Quot.sound` are classed as standard axioms.

The report lists each distinct `@[extern "lu_…"]` symbol as an assumed
interface, including those exercised by native tests. Modules without
indexed statements are listed for review. Compare these lists with the
reference corpus and sanitizer results to choose where to add tests and
proofs. One theorem may cover a single example or a general property.
