# SPDX-License-Identifier: Apache-2.0
"""Memory ranges with and without headings."""

from corpus import Case

CASES = [
    Case("behavior", "lsmem", name, args, reference="util-linux")
    for name, args in (
        ("short-output", ("-o", "RANGE")),
        ("no-headings", ("-n", "-o", "RANGE")),
        ("headings-last", ("--output", "RANGE", "--noheadings")),
    )
]
