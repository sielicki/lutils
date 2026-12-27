# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("unix2dos", "mixed", stdin=b"one\r\ntwo\nthree\rend\x00\xff"),
    busybox("unix2dos", "override", ("-u",), stdin=b"a\nb\r\nc\r"),
    busybox("unix2dos", "in-place", ("alias", "second"),
            links=(("alias", "first"),), hardlinks=(("saved", "first"),),
            modes=(("first", 0o751),),
            files=(("first", b"a\r\nb\n"), ("second", b"c\r\rd\n"))),
]
