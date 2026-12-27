# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("ed", "append", stdin=b"a\none\ntwo\n.\n1,$p\n"),
    busybox("ed", "delete", ("-s", "text"), files=(("text", b"a\nb\nc\nd\n"),),
            stdin=b"2,3d\n,p\n"),
    busybox("ed", "change", stdin=b"a\nabc\nxyz\n.\n1c\none\ntwo\n.\n1,2p\n$p\n"),
    busybox("ed", "insert", stdin=b"a\nright\n.\n1i\nleft\n.\n,p\n"),
    busybox("ed", "addresses", ("-s", "a"), files=(("a", b"a\nbb\nc\n"),),
            stdin=b"1p\n.p\n$=\nq\n"),
    busybox("ed", "binary", ("-s", "a"), files=(("a", b"\xff\x00a\nb"),), stdin=b",p\nq\n"),
    busybox("ed", "count", ("a",), files=(("a", b"ab\n"),), stdin=b"q\n"),
]
