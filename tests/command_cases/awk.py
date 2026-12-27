# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("awk", "fields", ("{print NR, NF, $1, $NF}",), stdin=b"a\tb c\n last  line"),
    busybox("awk", "delimiter", ("-F:", "{print $2, $3, NF}"), stdin=b"x::z\nx:y:\n"),
    busybox("awk", "nonempty", ("NF { print }",), stdin=b"\n \t\n a  b \n"),
    busybox("awk", "zero-fields", ("{print NF, $NF}",), stdin=b" \t \n\nx y\t\n"),
    busybox("awk", "raw", ("{ print $0 }",), stdin=b"\xff\n\nlast"),
    busybox("awk", "missing", ("NR == 2 {print $7, $1;}",), stdin=b"first\nsecond\nthird\n"),
    busybox("awk", "files", ("-f", "code", "a", "b"),
            files=(("code", b"FNR==1 {print FILENAME, NR, FNR, $1}\n"),
                   ("a", b"one here\ntwo\n"), ("b", b"three\n"))),
    busybox("awk", "begin-variable", ("-v", "v=ok", "BEGIN {print v}"), stdin=b"ignored\n"),
    busybox("awk", "begin-add", ("BEGIN {print 1+2}",)),
    busybox("awk", "begin-length", ('BEGIN {print length("abc")}',)),
    busybox("awk", "sum-column", ("{s += $2} END {print s}",), stdin=b"abc:3 1\ndef:4 2\n"),
    busybox("awk", "skip-header", ("NR>1 {print $1}",), stdin=b"abc 2\ndef 3\n"),
    busybox("awk", "sum-across-files", ("-F:", "-v", "start=1.25", "-f", "prog", "a", "b"),
            files=(("prog", b'BEGIN {s=start; print "begin", s}\n'
                            b'$2 >= 0 {s += $2; print FILENAME, FNR, NR, s}\n'
                            b'END {print "total", s}\n'),
                   ("a", b"first:2.5\nskip:-4\n"), ("b", b"more:3"))),
    busybox("awk", "matching-label", ("-vkey=foo", '$1 == key {n++; print $2} END {print n}'),
            stdin=b"bar 1\nfoo 002\nfoo x\n"),
    busybox("awk", "repeated-binding", ("-vx=one", "-v", "x=a=b", 'BEGIN {print x, "{,;}"}')),
    busybox("awk", "end-only", ("END {print NR}",), stdin=b"one\ntwo"),
    busybox("awk", "empty-input", ("BEGIN {s=12} {s -= $1} END {print s, NR}",)),
    busybox("awk", "byte-length", ("{print length($1), $1}",), stdin=b"\xff x\nabc y\n"),
]
