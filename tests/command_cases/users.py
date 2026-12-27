# SPDX-License-Identifier: Apache-2.0
"""Compare GNU users against private Linux x86-64 utmpx databases."""

import struct

from corpus import Case


LOGIN_PROCESS = 6
USER_PROCESS = 7
DEAD_PROCESS = 8


def record(name: bytes, kind: int = USER_PROCESS) -> bytes:
    # A 384-byte record with ut_line at 8, ut_user at 44 and ut_host at 76.
    return struct.pack("<h6x32s4x32s256s52x", kind, b"tty1", name, b"host.example")


def database(name: str, *records: bytes) -> Case:
    return Case("gnu", "users", name, args=("utmp",),
                files=(("utmp", b"".join(records)),))


CASES = [
    database("empty-database"),
    database("no-active-users", record(b"login", LOGIN_PROCESS),
             record(b""), record(b"gone", DEAD_PROCESS)),
    database("mixed-sessions", record(b"zed"), record(b"gone", DEAD_PROCESS),
             record(b"alice"), record(b"login", LOGIN_PROCESS), record(b"zed")),
    database("full-width-names", record(b"x" * 31 + b"z"),
             record(b"x" * 31), record(b"x" * 31 + b"a")),
    database("embedded-nul", record(b"bob\0stale"), record(b"\0hidden"), record(b"amy")),
    database("space-padding", record(b"ab c".ljust(32)), record(b"ab   "), record(b"ab b")),
    database("utf8-sort", record("zoë".encode()), record("ánna".encode()),
             record(b"zoe"), record(b"Zoe")),
    database("partial-last-record", record(b"complete"), record(b"partial")[:-1]),
    Case("gnu", "users", "dash-file", args=("-",), stdin=record(b"stream"),
         files=(("-", record(b"file")),)),
]
