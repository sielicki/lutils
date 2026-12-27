# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("awk", "fields", ("{print NR, NF, $1, $NF}",), stdin=b"a\tb c\n last  line"),
    busybox("awk", "delimiter", ("-F:", "{print $2, $3, NF}"), stdin=b"x::z\nx:y:\n"),
    busybox("awk", "nonempty", ("NF { print }",), stdin=b"\n \t\n a  b \n"),
    busybox("awk", "raw", ("{ print $0 }",), stdin=b"\xff\n\nlast"),
    busybox("awk", "missing", ("NR == 2 {print $7, $1;}",), stdin=b"first\nsecond\nthird\n"),
    busybox("awk", "files", ("-f", "code", "a", "b"),
            files=(("code", b"FNR==1 {print FILENAME, NR, FNR, $1}\n"),
                   ("a", b"one here\ntwo\n"), ("b", b"three\n"))),
]
