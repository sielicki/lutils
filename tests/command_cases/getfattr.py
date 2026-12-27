# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("getfattr", "list", ("file",), files=(("file", b"data"),)),
    busybox("getfattr", "missing-file", ("-d", "missing")),
    busybox("getfattr", "missing-name", ("-n", "user.missing", "file"),
            files=(("file", b""),)),
]
