# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("bc", "precedence", stdin=b"2+3*4; (2+3)*4; 2^3^2\n"),
    busybox("bc", "division", stdin=b"-11 / 3\n11 % 3\n(15-3)/-4\n"),
    busybox("bc", "variables", ("-q",), stdin=b"a=9; b=a*a; a=b+1\nb+a\nquit\n42\n"),
    busybox("bc", "file-stdin", ("calc",), files=(("calc", b"x=2^64\nx\n"),), stdin=b"x+1\n"),
    busybox("bc", "wrapped", stdin=b"10^80+1\n"),
]
