# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("setarch", "compat32", ("linux32", "uname", "-m")),
    busybox("setarch", "native", ("linux64", "uname", "-m")),
    busybox("setarch", "exit-status", ("linux64", "--", "sh", "-c", "exit 19")),
    busybox("setarch", "argument-boundary", ("linux32", "printf", "<%s>", "-R", "two words")),
]
