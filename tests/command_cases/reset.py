# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("reset", "redirected", stdin=b"untouched\n"),
]
