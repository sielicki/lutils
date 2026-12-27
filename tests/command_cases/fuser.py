# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("fuser", "unused", ("data",), files=(("data", b"x"),)),
    busybox("fuser", "quiet-unused", ("-s", "other", "alias"),
            files=(("data", b"x"), ("other", b"y")), links=(("alias", "data"),)),
]
