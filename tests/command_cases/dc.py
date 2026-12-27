# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("dc", "stdin", stdin=b"12 5 - 3 * p\n"),
    busybox("dc", "negative", ("-e", "_7 3 / p")),
    busybox("dc", "exponent", ("-e", "2 8^p")),
    busybox("dc", "stack", ("-e", "5d+", "-e", "3rf")),
    busybox("dc", "quotient-remainder", ("-f", "code"), files=(("code", b"34 5 ~ f\n"),)),
    busybox("dc", "file", ("calc",), files=(("calc", b"2 2 + # subtotal\n3*p\n"),)),
]
