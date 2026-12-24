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
