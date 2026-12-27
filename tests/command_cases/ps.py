# SPDX-License-Identifier: Apache-2.0
"""Stable command names and process selection."""

from corpus import Case

CASES = [
    Case("behavior", "ps", name, args, reference="procps")
    for name, args in (
        ("init-name", ("-p", "1", "-o", "comm=")),
        ("init-and-absent", ("-p", "1,999999999", "-o", "comm=")),
        ("duplicate-selection", ("-p", "1,1", "-o", "comm=")),
        ("missing-parent", ("-p", "999999998", "-o", "ppid=")),
        ("missing-list", ("-p", "999999998,999999999", "-o", "comm=")),
    )
]
