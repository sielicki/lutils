# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("less", "binary-stdin", stdin=b"\x00\xffone\ntwo"),
    busybox("less", "pager-options", ("-FN", "a", "b"), stdin=b"unused",
            files=(("a", b"\none\n"), ("b", b"two\n"))),
    busybox("less", "double-dash", ("--", "-name"), files=(("-name", b"contents"),)),
]
