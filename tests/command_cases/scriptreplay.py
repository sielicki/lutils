# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("scriptreplay", "default", ("timing",),
            files=(("timing", b"0.000000 2\n0.0 3\n"), ("typescript", b"a\0b\xffcunused"))),
    busybox("scriptreplay", "explicit", ("timing", "session", "1.5"),
            files=(("timing", b"0 3\n0 1\n"), ("session", b"\r\nab"))),
    busybox("scriptreplay", "empty", ("times",), files=(("times", b""), ("typescript", b"data"))),
]
