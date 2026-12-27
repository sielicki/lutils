# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("taskset", "mask", ("-p", "1")),
    busybox("taskset", "cpu-list", ("-cp", "1")),
]
