# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("killall", "missing", ("-0", "lutils_no_pid_0000000")),
    busybox("killall", "quiet", ("-q", "-0", "lutils_no_pid_0000000")),
]
