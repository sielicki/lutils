# SPDX-License-Identifier: Apache-2.0
"""Reference cases for expr values, arithmetic, and comparison rules."""

from command_cases import coreutils
from corpus import Case


CASES = [
    *coreutils("expr", "empty-literal", ("",)),
    *coreutils("expr", "length-whitespace", ("length", " a\tb\n")),
    *coreutils("expr", "subtract-to-zero", ("57", "-", "57")),
    Case("gnu", "expr", "product-beyond-uint64", args=("4294967296", "*", "4294967296")),
    *coreutils("expr", "negative-quotient", ("-17", "/", "5")),
    *coreutils("expr", "negative-remainder", ("-17", "%", "5")),
    *coreutils("expr", "leading-zero-equality", ("00042", "=", "42")),
    *coreutils("expr", "numeric-order", ("10", ">", "2")),
    *coreutils("expr", "mixed-string-order", ("10", "<", "2x")),
    *coreutils("expr", "lexical-order", ("file10", ">=", "file2")),
]
