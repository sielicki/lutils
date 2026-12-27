# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("fsync", "single", ("data",), files=(("data", b"unchanged\0"),)),
    busybox("fsync", "data-only", ("-d", "a", "b"), files=(("a", b"one"), ("b", b"two"))),
    busybox("fsync", "leading-dash", ("--", "-d"), files=(("-d", b"file"),)),
    busybox("fsync", "missing-then-valid", ("absent", "data"), files=(("data", b"ok"),)),
]
