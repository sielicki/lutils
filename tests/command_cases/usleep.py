# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("usleep", "zero", ("0",)),
    busybox("usleep", "submillisecond", ("123",)),
    busybox("usleep", "timed", ("50000",), min_runtime=0.045),
]
