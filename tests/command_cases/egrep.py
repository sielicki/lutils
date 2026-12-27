# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("egrep", "alternation", ("-n", "^red$|^blue$"), stdin=b"red\nblue\nbluer\n"),
    busybox("egrep", "repetition", ("-ic", "a+b"), stdin=b"AB\naab\nb\n"),
    busybox("egrep", "no-match", ("-q", "x+y"), stdin=b"x+y\n"),
]
