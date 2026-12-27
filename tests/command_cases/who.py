# SPDX-License-Identifier: Apache-2.0
"""Compare GNU who counts using only private login databases."""

import struct

from corpus import Case


def _record(user: bytes, *, kind=7, line=b"tty1", host=b"") -> bytes:
    # Linux x86-64 utmpx fields ut_type, ut_line, ut_user and ut_host.
    # The default type is USER_PROCESS.
    return struct.pack("<h6x32s4x32s256s52x", kind, line, user, host)


CASES = [
    Case("gnu", "who", "no-active-sessions", args=("-q", "utmp"),
         files=(("utmp", _record(b"init", kind=5) + _record(b"login", kind=6)
                 + _record(b"gone", kind=8)),)),
    Case("gnu", "who", "repeat-login-order", args=("utmp", "--count"),
         files=(("utmp", _record(b"zed") + _record(b"gone", kind=8)
                 + _record(b"alice", line=b"tty2") + _record(b"zed", line=b"tty3")),)),
    Case("gnu", "who", "full-width-name", args=("-q", "utmp"),
         files=(("utmp", _record(b"abcd" * 8, host=b"host.example")),)),
    Case("gnu", "who", "embedded-nul", args=("--count", "utmp"),
         files=(("utmp", _record(b"ada\0stale") + _record(b"bob")),)),
    Case("gnu", "who", "space-padding", args=("-qq", "--", "--"),
         files=(("--", _record(b"ada".ljust(32)) + _record(b"bob".ljust(32))),)),
    Case("gnu", "who", "multibyte-boundary", args=("--count", "--", "utmp"),
         files=(("utmp", _record(b"x" * 30 + "é".encode()) + _record("李".encode())),)),
    Case("gnu", "who", "partial-last-record", args=("-q", "utmp"),
         files=(("utmp", _record(b"first") + _record(b"short")[:-1]),)),
    Case("gnu", "who", "many-sessions", args=("-q", "utmp"),
         files=(("utmp", b"".join(_record(f"user{i}".encode()) for i in range(40))),)),
]
