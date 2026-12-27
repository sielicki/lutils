# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("readahead", "binary", ("data",), files=(("data", bytes(range(256)) * 32),)),
    busybox("readahead", "multiple", ("empty", "file"), files=(("empty", b""), ("file", b"text"))),
    busybox("readahead", "missing", ("absent", "data"), files=(("data", b"ok"),)),
]
