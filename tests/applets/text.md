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
- `more` provides noninteractive byte output for pipes with headers for multiple files. Terminal paging is pending.

- `od` displays byte or little-endian word dumps with `-t x1|x2|o1|o2`, `-A` and `-v`. `hexdump` shares that engine and supports `-C` with ASCII alongside the byte values.

- `printf` repeats formats containing `%s`, `%c`, `%b`, `%d`, `%i`, `%%` and text escapes.
- `ptx` builds a keyword-in-context index per line, with `-w` width and `-f` case folding.

- `shuf` samples without replacement with `-e` and `-n`. `tsort` orders whitespace-separated pairs and detects cycles.
- `join` performs an inner join on whitespace fields or a `-t` delimiter, with `-1`, `-2` or `-j` field selection.
