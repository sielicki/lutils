<!-- SPDX-License-Identifier: Apache-2.0 -->
# Text applet coverage

These are initial subsets. The smoke checks exercise the forms listed below.
Unless otherwise noted, transformations consume complete inputs and decode text
as UTF-8 using the repository's fallback for malformed data.

- `test` and `[` support truthiness, negation, integer and string comparisons, and the `-d`, `-e`, `-f`, `-h`, `-L`, `-n`, `-s`, `-z` predicates.

- `expr` evaluates a single integer operation or comparison, a string, or `length STRING`.

- `factor` uses trial division on unsigned 32-bit numbers from arguments or stdin.
- `numfmt` formats nonnegative integers with `--to=si`, `iec`, `iec-i` and `--suffix`.

- `fmt -w WIDTH` greedily reflows words across nonblank lines.
- `fold -w WIDTH` tracks Unicode column widths, tabs, CR and backspace. `-b` folds bytes.

- `nl` supports nonblank, all or no numbering and custom width, separator, start and increment.
- `pr` provides single-column pages with simple titles and numbering, `-t`, `-d`, `-f` and page length.
- `more` streams redirected input before named files, with file headers for multiple inputs. Terminal paging is pending.

- `od` displays byte or little-endian word dumps with `-t x1|x2|o1|o2`, `-A` and `-v`. `hexdump` shares that engine and supports `-C` with ASCII alongside the byte values.

- `printf` repeats formats containing `%s`, `%c`, `%b`, `%d`, `%i`, `%%` and text escapes.
- `ptx` builds a keyword-in-context index per line, with `-w` width and `-f` case folding.

- `shuf` samples without replacement with `-e` and `-n`. `tsort` orders whitespace-separated pairs and detects cycles.
- `sort` supports field keys with `-k`, a single-byte delimiter with `-t`, and stable unique keys with `-u`. Combine them with `-z` to process NUL-delimited records.
- `join` performs an inner join on whitespace fields or a `-t` delimiter, with `-1`, `-2` or `-j` field selection.

- `date` displays UTC now or parses fixed epoch and ISO dates with `-d`. Use `-Iseconds` for an ISO timestamp and `%N` or `%3N` for nanosecond or millisecond fields.
- `cal` displays a Gregorian month, the current UTC month or a year as stacked months.

- `pathchk` checks static length limits plus `-p` and `-P` portability rules. It does not probe each filesystem.
- `dircolors` emits sh or csh assignments from a small built-in table or simple keyword and extension rules.

- `sed` accepts `-n`, repeated `-e`, numeric, regex and `$` addresses, ranges including `/pattern/,+N`, nested command groups, `p`, `d`, `q`, `a`, `i`, `c` and substitutions. Patterns use POSIX basic regular expressions by default, extended with `-E` or `-r`. An empty substitution pattern reuses the last evaluated regex for replacements without capture references. Use `&` for the whole match or `\1` through `\9` for captures. The `g` and `p` flags can be combined. `-i[SUFFIX]` and `--in-place[=SUFFIX]` edit regular UTF-8 files in memory, replacing each path by rename. An optional suffix saves the original. Edits preserve ordinary permission bits and clear set-ID bits.

- `diff` reports a single changed region per text file in normal, unified (`-u`, `-U N`) or context (`-c`, `-C N`) format. The latter two default to three surrounding lines and accept header labels with `-L`. Use `-i` for case, `-b` for whitespace runs, `-w` for all spacing and `-Z` for trailing space. A region is skipped when all changes are blank (`-B`) or match a supplied basic regular expression (`-I`). Recursive comparisons (`-r`) support basename exclusions (`-x`), and `-q` reports only which files differ.
- `sdiff` compares corresponding line numbers with a configurable display width and optional common-line suppression. These tools do not compute a minimal edit script.
