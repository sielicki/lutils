# SPDX-License-Identifier: Apache-2.0
"""Compare expr values, diagnostics and statuses with the reference commands."""

from command_cases import coreutils
from corpus import Case


CASES = [
    *coreutils("expr", "empty-literal", ("",)),
    *coreutils("expr", "length-whitespace", ("length", " a\tb\n")),
    *coreutils("expr", "substr-middle", ("substr", "abcd", "2", "2")),
    *coreutils("expr", "substr-past-end", ("substr", "abcd", "3", "9")),
    *coreutils("expr", "index-last", ("index", "abcd", "d")),
    *coreutils("expr", "index-first-of-set", ("index", "abcd", "db")),
    *coreutils("expr", "index-absent", ("index", "abcd", "xy")),
    *coreutils("expr", "match-length", ("match", "abc", "a.*")),
    *coreutils("expr", "match-anchored", ("match", "abc", "b.*")),
    Case("gnu", "expr", "substr-invalid", ("substr", "abcd", "bad", "1")),
    Case("gnu", "expr", "substr-zero-position", ("substr", "abcd", "0", "1")),
    Case("gnu", "expr", "substr-negative-length", ("substr", "abcd", "2", "-1")),
    Case("gnu", "expr", "substr-zero-value", ("substr", "a-00b", "2", "3")),
    Case("gnu", "expr", "substr-locale", ("substr", "aλb", "2", "1")),
    Case("gnu", "expr", "index-locale", ("index", "aλb", "b")),
    Case("gnu", "expr", "index-empty-set", ("index", "abcd", "")),
    Case("gnu", "expr", "match-locale-length", ("match", "aλb", ".*")),
    Case("gnu", "expr", "match-first-group", ("match", "abc123", r"a\(bc\)\([0-9]*\)")),
    Case("gnu", "expr", "match-absent-group", ("match", "abc", r"\(x\)")),
    Case("gnu", "expr", "match-zero-group", ("match", "x0y", r"x\(0\)y")),
    Case("gnu", "expr", "match-back-reference", ("ababx", ":", r"\(ab\)\1")),
    Case("gnu", "expr", "match-invalid-pattern", ("match", "abc", r"\(")),
    *coreutils("expr", "subtract-to-zero", ("57", "-", "57")),
    Case("gnu", "expr", "product-beyond-uint64", args=("4294967296", "*", "4294967296")),
    *coreutils("expr", "negative-quotient", ("-17", "/", "5")),
    *coreutils("expr", "negative-remainder", ("-17", "%", "5")),
    Case("gnu", "expr", "divide-by-zero", ("1", "/", "0")),
    *coreutils("expr", "leading-zero-equality", ("00042", "=", "42")),
    *coreutils("expr", "numeric-order", ("10", ">", "2")),
    *coreutils("expr", "mixed-string-order", ("10", "<", "2x")),
    *coreutils("expr", "lexical-order", ("file10", ">=", "file2")),
]
