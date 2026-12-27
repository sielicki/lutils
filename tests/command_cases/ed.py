# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox
from corpus import Case


CASES = [
    busybox("ed", "append", stdin=b"a\none\ntwo\n.\n1,$p\n"),
    busybox("ed", "empty-append", ("-s", "text"), files=(("text", b"a\nb\n"),),
            stdin=b"1p\na\n.\n.p\nq\n"),
    busybox("ed", "delete", ("-s", "text"), files=(("text", b"a\nb\nc\nd\n"),),
            stdin=b"2,3d\n,p\n"),
    busybox("ed", "change-last", stdin=b"a\nabc\nxyz\n.\n2c\none\ntwo\n.\n,p\n"),
    busybox("ed", "insert-empty", stdin=b"i\nfirst\n.\n,p\n"),
    busybox("ed", "addresses", ("-s", "a"), files=(("a", b"a\nbb\nc\n"),),
            stdin=b"1p\n.p\n$=\nq\n"),
    busybox("ed", "binary", ("-s", "a"), files=(("a", b"\xff\x00a\nb"),), stdin=b",p\nq\n"),
    busybox("ed", "count", ("a",), files=(("a", b"ab\n"),), stdin=b"q\n"),
]

# POSIX ed, Insert and Change commands (https://man7.org/linux/man-pages/man1/ed.1p.html).
# BusyBox 1.37 insertLine links the new line before the current one, then
# findLine reuses the stale cursor. Printing can skip the inserted text.
for locale, suffix in (("C", ""), ("C.UTF-8", "-utf8")):
    CASES.extend([
        Case("behavior", "ed", "change" + suffix, locale=locale,
             stdin=b"a\nabc\nxyz\n.\n1c\none\ntwo\n.\n1,2p\n$p\n", expected=b"one\ntwo\nxyz\n"),
        Case("behavior", "ed", "insert" + suffix, locale=locale,
             stdin=b"a\nright\n.\n1i\nleft\n.\n,p\n", expected=b"left\nright\n"),
    ])
