# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("dos2unix", "mixed", stdin=b"one\r\ntwo\nthree\rend\x00\xff"),
    busybox("dos2unix", "override", ("-d",), stdin=b"a\nb\r\nc\r"),
    busybox("dos2unix", "in-place", ("alias", "second"),
            links=(("alias", "first"),), hardlinks=(("saved", "first"),),
            modes=(("first", 0o751),),
            files=(("first", b"a\r\nb\n"), ("second", b"c\r\rd\n"))),
]
