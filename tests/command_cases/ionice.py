# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("ionice", "current"),
    busybox("ionice", "self", ("-p", "0")),
    busybox("ionice", "init", ("1",)),
]
