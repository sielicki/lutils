# SPDX-License-Identifier: Apache-2.0
import base64

from command_cases import busybox


def part(name, data):
    return (b"Content-Type: application/octet-stream\n"
            b"Content-Disposition: inline; filename=\"" + name + b"\"\n"
            b"Content-Transfer-Encoding: base64\n\n" + base64.encodebytes(data))


MIXED = (b'Mime-Version: 1.0\nContent-Type: multipart/mixed; boundary="fixture"\n\n'
         b'--fixture\n' + part(b"first", b"\x00\xff") + b'\n--fixture\n' +
         b'Content-Type: text/plain\nContent-Disposition: inline; filename="second"\n'
         b'Content-Transfer-Encoding: 7bit\n\nsecond\n--fixture--\n')


CASES = [
    busybox("reformime", "binary", ("-x", "out-"), stdin=part(b"one", bytes(range(128)))),
    busybox("reformime", "mixed", ("-x", "out-"), stdin=MIXED),
]
