# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("linux32", "machine", ("uname", "-m")),
    busybox("linux32", "arguments", ("--", "printf", "<%s>", "--help", "a b")),
    busybox("linux32", "child-options", ("printf", "<%s>", "--version", "-R", "--", "")),
    busybox("linux32", "status", ("sh", "-c", "exit 13")),
]
