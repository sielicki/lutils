# SPDX-License-Identifier: Apache-2.0
"""Reference inputs for factor's decimal operands and standard input."""

from command_cases import coreutils


CASES = [
    *coreutils("factor", "zero-and-one", ("0", "1", "2")),
    *coreutils("factor", "leading-zeros", ("0008", "009", "010")),
    *coreutils("factor", "repeated-operands", ("35", "7", "35", "4")),
    *coreutils("factor", "repeated-factors", ("49", "64", "72")),
    *coreutils("factor", "short-exponents", ("-h", "12")),
    *coreutils("factor", "long-exponents", ("--exponents", "12", "3000", "1024", "0", "1", "17")),
    *coreutils("factor", "exponents-stdin", ("--exponents", "--"), stdin=b"49\t48\n35"),
    *coreutils("factor", "operands-ignore-stdin", ("18", "5"), stdin=b"21\n"),
    *coreutils("factor", "end-of-options", ("--", "15", "16")),
    *coreutils("factor", "stdin-after-dash-dash", ("--",), stdin=b"6\n10\n"),
    *coreutils("factor", "stdin-mixed-whitespace", stdin=b"  3\t\t25\n\n 14  8\n"),
    *coreutils("factor", "stdin-no-final-newline", stdin=b"27\n11"),
    *coreutils("factor", "stdin-whitespace-only", stdin=b" \t\n\n"),
]
