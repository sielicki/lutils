# SPDX-License-Identifier: Apache-2.0
"""Compare bytes and names after resizing regular files with GNU truncate."""

from corpus import Case


FILES = (("src", b"abc"), ("dst", b"abcde"))
CASES = [
    Case("gnu", "truncate", name, args, files=FILES)
    for name, args in [
        ("extend", ("-s", "+2", "dst")),
        ("reduce", ("-s", "-1", "dst")),
        ("reference", ("-r", "src", "dst")),
        ("long-reference", ("--reference=src", "dst")),
        ("at-most", ("-s", "<2", "dst")),
        ("round-up", ("-s", "%3", "dst")),
        ("io-blocks", ("--io-blocks", "-s", "1", "dst")),
        ("long-size", ("--size=2", "dst")),
        ("attached-size", ("-s2", "dst")),
        ("binary-unit", ("-s", "1K", "dst")),
        ("terminator", ("-s", "2", "--", "dst")),
        ("at-least", ("-s>4", "src", "dst")),
        ("round-down", ("-s/3", "src", "dst")),
        ("reduce-past-zero", ("--size", "-4", "src", "dst", "new")),
        ("relative-reference", ("-rsrc", "-s+1", "src", "dst", "new")),
        ("short-block-flags", ("-cos+1", "dst", "new")),
        ("decimal-unit", ("-s1KB", "dst")),
        ("iec-unit", ("--size=+1KiB", "dst")),
        ("unit-only", ("-sK", "new")),
        ("options-after-file", ("dst", "-s+2", "--no-create", "missing", "src")),
        ("literal-options", ("-s", "2", "--", "-s0", "--no-create")),
    ]
]
