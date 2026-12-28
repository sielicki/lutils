# SPDX-License-Identifier: Apache-2.0
"""Compare TFTP files, streams and real UDP transactions with the pinned BusyBox."""

from command_cases import busybox

SERVER = ("127.0.0.1", "{port}")


def request(opcode, name):
    raw = bytes([0, opcode]) + name + b"\0octet\0"
    # BusyBox builds with progress support also query the size.
    return raw, raw + b"tsize\0" + b"0\0"


CASES = [
    busybox("tftp", "get", ("-g", "-r", "dir/data", *SERVER), udp=(
        (request(1, b"dir/data"), b"\0\3\0\1binary\x00\xff"),
        ((b"\0\4\0\1",), None),
    )),
    busybox("tftp", "get-empty", ("-g", "-l", "-", "-r", "data", *SERVER), udp=(
        (request(1, b"data"), b"\0\3\0\1"),
        ((b"\0\4\0\1",), None),
    )),
    busybox("tftp", "put-stdin", ("-p", "-l", "-", "-r", "data", *SERVER),
            stdin=b"\0payload\xff", udp=(
                (request(2, b"data"), b"\0\4\0\0"),
                ((b"\0\3\0\1\0payload\xff",), b"\0\4\0\1"),
            )),
]
