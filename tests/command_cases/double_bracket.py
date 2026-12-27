# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("[[", "empty", ("]]",)),
    busybox("[[", "literal", ("two words", "=", "two words", "]]")),
    busybox("[[", "integer", ("-42", "-gt", "0", "]]")),
    busybox("[[", "exists", ("-f", "a", "]]"), files=(("a", b""),)),
]
