# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("chrt", "init-policy", ("-p", "1")),
]
