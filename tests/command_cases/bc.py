# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("bc", "precedence", stdin=b"2+3*4; (2+3)*4; 2^3^2\n"),
    busybox("bc", "division", stdin=b"-11 / 3\n11 % 3\n(15-3)/-4\n"),
    busybox("bc", "library-scale", ("-l",), stdin=b"3/2\n"),
    busybox("bc", "signed-quotients", ("-ql",),
            stdin=b"scale\n-1/6; 6/-3; 0/7; 10000000000000000000000001/3\n"),
    busybox("bc", "scaled-variables", ("-l", "calc"),
            files=(("calc", b"x=1/3; y=1/2\n"),), stdin=b"x*3; y^2; (x+y)/(1-y)\n"),
    busybox("bc", "scale-change", ("-l",),
            stdin=b"scale=3; x=2/3; 1/x; 1%x\nscale=0; x+1; 7/2\n"),
    busybox("bc", "variables", ("-q",), stdin=b"a=9; b=a*a; a=b+1\nb+a\nquit\n42\n"),
    busybox("bc", "file-stdin", ("calc",), files=(("calc", b"x=2^64\nx\n"),), stdin=b"x+1\n"),
    busybox("bc", "wrapped", stdin=b"10^80+1\n"),
]
