# SPDX-License-Identifier: Apache-2.0
"""Stable command names and process selection."""

from corpus import Case

CASES = [
    Case("behavior", "ps", name, args, reference="procps")
    for name, args in (
        ("pid-padding", ("-p", "1", "-o", "pid=")),
        ("no-headers", ("--no-headers", "-p", "1", "-o", "pid")),
        ("long-pid", ("--pid", "1", "-o", "pid=")),
        ("pid-header", ("-p", "1", "-o", "pid")),
        ("pid-label", ("-p", "1", "-o", "pid=ID")),
        ("wide-label", ("-o", "pid=IDENTIFIER", "--pid", "1")),
        ("hidden-label", ("--pid", "1", "-o", "pid=IDENTIFIER", "--no-headers")),
        ("parent-header", ("-p", "1", "-o", "ppid")),
        ("command-label", ("--pid=1", "-o", "comm=NAME")),
        ("missing-with-header", ("--pid", "999999999", "-o", "pid=ID")),
        ("init-name", ("-p", "1", "-o", "comm=")),
        ("init-and-absent", ("-p", "1,999999999", "-o", "comm=")),
        ("duplicate-selection", ("-p", "1,1", "-o", "comm=")),
        ("missing-parent", ("-p", "999999998", "-o", "ppid=")),
        ("missing-list", ("-p", "999999998,999999999", "-o", "comm=")),
    )
]
