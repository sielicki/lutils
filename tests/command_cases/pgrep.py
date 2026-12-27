# SPDX-License-Identifier: Apache-2.0
"""Select the live harness via a temporary PID file or standard input."""

import os

from corpus import Case

PID = str(os.getpid()).encode()
LIVE = PID + b"\n"

CASES = [
    Case("behavior", "pgrep", name, args, files=(("pidfile", data),), reference="procps")
    for name, args, data in (
        ("short-full", ("-F", "pidfile", "-f", "."), LIVE),
        ("long-full", ("--pidfile=pidfile", "-f", "."), LIVE),
        ("no-pattern", ("--pidfile", "pidfile"), PID),
        ("attached-count", ("-Fpidfile", "-c"), b" \t+0" + PID + b" note\n"),
        ("first-line", ("-F", "pidfile"), b"999999999\n" + LIVE),
        ("last-option", ("-F", "missing", "--pidfile=pidfile"), LIVE),
        ("absent", ("--pidfile=pidfile", "-c"), b"999999999\n"),
        ("bad-token", ("-F", "pidfile", "-c"), PID + b"x\n"),
        ("empty", ("-F", "pidfile"), b""),
        ("overflow", ("-F", "pidfile"), b"9223372036854775808\n"),
    )
] + [
    Case("behavior", "pgrep", "stdin", ("-F", "-"), stdin=LIVE, reference="procps"),
    Case("behavior", "pgrep", "missing", ("-F", "missing"), reference="procps"),
]
