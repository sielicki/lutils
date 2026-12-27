# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("uuencode", "empty", ("empty",)),
    busybox("uuencode", "classic", ("name with space",), stdin=b"\0foo\xff"),
    busybox("uuencode", "file-mode", ("data", "test"), files=(("data", bytes(range(46))),),
            modes=(("data", 0o751),)),
    busybox("uuencode", "base64-wrapped", ("-m", "blob"), stdin=bytes(range(92))),
]
