# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("fgrep", "literal", ("-n", "a.b"), stdin=b"a.b\naab\nabc\n"),
    busybox("fgrep", "whole-line", ("-ix", "a|b", "input"), files=(("input", b"a\nA|B\n_a|b\n"),)),
    busybox("fgrep", "no-match", ("-q", "[01]"), stdin=b"01\n"),
]
