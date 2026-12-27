# SPDX-License-Identifier: Apache-2.0
"""The final bracket is syntax. Earlier brackets can be expression data."""

from corpus import Case

CASES = [
    Case("gnu", "[", name, args)
    for name, args in (
        ("empty-expression", ("]",)),
        ("literal-close", ("]", "]")),
        ("compare-close", ("]", "=", "]", "]")),
        ("empty-string", ("-z", "", "]")),
        ("negation", ("!", "-z", "x", "]")),
        ("negative-comparison", ("-8", "-gt", "-7", "]")),
        ("missing-close", ("value",)),
    )
]
