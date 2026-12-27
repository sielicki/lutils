# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("ascii", "complete-table"),
    busybox("ascii", "ignore-stdin", stdin=b"\nignored\x00"),
]
