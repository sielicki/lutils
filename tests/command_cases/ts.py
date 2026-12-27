# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("ts", "empty"),
    busybox("ts", "literal", ("[%%]",), stdin=b"a\n\nlast"),
    busybox("ts", "binary-lines", ("T",), stdin=b"\xff\xfe\r\nnext\n\x80"),
    busybox("ts", "since-start", ("-s", "%H:%M"), stdin=b"first\nsecond\n"),
    busybox("ts", "since-previous", ("-i", "%H:%M"), stdin=b"first\nsecond\n"),
]
