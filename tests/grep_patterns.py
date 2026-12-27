# SPDX-License-Identifier: Apache-2.0
"""Compare the Lean grep -P matcher with GNU on all short records over a small alphabet."""

from itertools import product, zip_longest
from pathlib import Path
import sys

from corpus import Case
from reference import describe_difference, execute, reference_command


PATTERNS = (
    r"a|ab", r"ab|a", r"(?:|a)", r"a*b?", r"(?:ab|a)+b",
    r"([ab]+)\1", r"(a|ab):\1", r"([ab])+\1", r"(a)?b\1",
    r"(?<=:)a+", r"(?<!a)b(?!:)", r"\b[a-b]+(?=:)", r"^[^:]*$",
)


def main():
    # One process per pattern and flag set. Keep the final record unterminated.
    records = [bytes(row) for n in range(5) for row in product(b"abA:", repeat=n)]
    data = b"\n".join(records)
    gnu = reference_command("gnu", "grep")
    lutils = [str(Path(sys.argv[1]).absolute())]
    for pattern, flags in product(PATTERNS, ("-Pn", "-Pxi", "-Pnbo")):
        case = Case("gnu", "grep", "short-records", (flags, pattern), stdin=data)
        expected = execute(gnu, case)
        if expected[0] not in (0, 1) or expected[2]:
            raise AssertionError((case.args, expected[0], expected[2]))
        observed = execute(lutils, case)
        if observed[1] != expected[1]:
            lines = zip_longest(expected[1].splitlines(True), observed[1].splitlines(True))
            mismatch = next(pair for pair in lines if pair[0] != pair[1])
            raise AssertionError((case.args, "first differing output lines", mismatch))
        if observed != expected:
            raise AssertionError((case.args, describe_difference(expected, observed)))
    print(f"Checked {len(PATTERNS)} patterns in three modes on {len(records)} records against GNU")


if __name__ == "__main__":
    main()
