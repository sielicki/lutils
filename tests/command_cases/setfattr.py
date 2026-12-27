# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("setfattr", "empty", ("-n", "user.empty", "file"), files=(("file", b""),)),
    busybox("setfattr", "multiple", ("-nuser.note", "-v", "memo", "a", "b"),
            files=(("a", b"first"), ("b", b"second"))),
    busybox("setfattr", "missing-name", ("-x", "user.gone", "file"), files=(("file", b""),)),
]
