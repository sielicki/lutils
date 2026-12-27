# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("time", "command", ("-f", "%C (%x)", "echo", "one", "two")),
    busybox("time", "status", ("-f", "exit=%x", "sh", "-c", "exit 3")),
    busybox("time", "child-flags", ("-f", "%x", "printf", "%s", "--help")),
]
