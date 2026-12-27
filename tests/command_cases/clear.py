# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("clear", "terminal-sequences"),
    busybox("clear", "ignore-stdin", stdin=b"leave me unread\n"),
]
