# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("tree", "nested", files=(("branch/leaf", b"x"), (".hidden", b""), ("z", b"")),
            dirs=("branch/empty",), links=(("branch/loop", ".."), ("dangling", "missing"))),
    busybox("tree", "several-roots", ("a", "b"), dirs=("a", "b"), files=(("b/file", b""),)),
    busybox("tree", "missing", ("absent",)),
]
