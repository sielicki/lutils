# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("linux64", "machine", ("uname", "-m")),
    busybox("linux64", "arguments", ("--", "printf", "<%s>", "--help", "a b")),
    busybox("linux64", "status", ("sh", "-c", "exit 13")),
]
