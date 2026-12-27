# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("xxd", "grouped", stdin=bytes(range(16)) + b"Hi!\xff"),
    busybox("xxd", "range", ("-s", "2", "-l", "4", "-g", "1", "-c", "4", "data"),
            files=(("data", b"0123456789"),)),
    busybox("xxd", "limited", ("-p", "-l", "5", "/dev/zero"), output_limit=32),
    busybox("xxd", "plain", ("-p", "-c", "3"), stdin=b"\xff\x00abc"),
    busybox("xxd", "reverse-plain", ("-r", "-p"), stdin=b"00ff 41\n4243\n"),
    busybox("xxd", "reverse", ("-r",), stdin=b"00000000: 6162 6300                                abc.\n"),
]
