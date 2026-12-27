# SPDX-License-Identifier: Apache-2.0
"""Compare the same signal lookups with util-linux and GNU without sending signals."""

from corpus import Case

CASES = [
    Case(family, "kill", name, args, reference=provider)
    for name, args in (
        ("number", ("-l", "1")),
        # lutils translates names to numbers (see check_kill_extra.py).
        # This util-linux release prints canonical names for these operands.
        ("name", ("-l", "TERM")),
        ("sig-prefix", ("--list", "SIGINT")),
        ("lowercase", ("-l", "sigpipe")),
        ("exit-status", ("-l", "137")),
        ("last-standard", ("-l", "31")),
        ("alias", ("-l", "IOT")),
    )
    for family, provider in (("behavior", "util-linux"), ("gnu", "gnu"))
]
