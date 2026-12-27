# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("xxd", "grouped", stdin=bytes(range(16)) + b"Hi!\xff"),
    busybox("xxd", "range", ("-s", "2", "-l", "4", "-g", "1", "-c", "4", "data"),
            files=(("data", b"0123456789"),)),
    busybox("xxd", "limited", ("-p", "-l", "5", "/dev/zero"), output_limit=32),
    busybox("xxd", "plain", ("-p", "-c", "3"), stdin=b"\xff\x00abc"),
    busybox("xxd", "include-stdin", ("-i",), stdin=b"abcdef"),
    busybox("xxd", "include-default-width", ("-i",), stdin=bytes(range(13))),
    busybox("xxd", "include-explicit-stdin", ("-i", "-"), stdin=b"\0\xff"),
    busybox("xxd", "include-empty-file", ("-i", "empty"), files=(("empty", b""),)),
    busybox("xxd", "include-identifier", ("-i", "9-dir/café file.bin"),
            files=(("9-dir/café file.bin", b"\x00\x80\xfe\xff"),)),
    busybox("xxd", "include-operand", ("-i", "--", "-ic4"), files=(("-ic4", b"hi"),)),
    busybox("xxd", "include-one-column", ("-ic1",), stdin=b"\x00\xff"),
    busybox("xxd", "include-zero-columns", ("-i", "-c", "0"), stdin=bytes(range(24))),
    busybox("xxd", "include-range", ("-i", "-s2", "-l5", "-g3", "-c2", "-o-9", "data"),
            files=(("data", b"0123456789"),)),
    busybox("xxd", "include-zero-limit", ("-i", "-s2", "-l0", "data"), files=(("data", b"abc"),)),
    busybox("xxd", "include-limited", ("-i", "-l", "12", "/dev/zero"), output_limit=256),
    busybox("xxd", "include-wide", ("-ic4097",), stdin=bytes(range(256)) * 16 + b"XY"),
    busybox("xxd", "include-plain", ("-pi", "input"), files=(("input", bytes(range(31))),)),
    busybox("xxd", "reverse-plain", ("-r", "-p"), stdin=b"00ff 41\n4243\n"),
    busybox("xxd", "reverse", ("-r",), stdin=b"00000000: 6162 6300                                abc.\n"),
]
