# SPDX-License-Identifier: Apache-2.0
from corpus import Case


ARCHIVE = (b"!<arch>\n" + b"name/".ljust(16) + b"0".ljust(12) + b"0".ljust(6) * 2
           + b"100644".ljust(8) + b"3".ljust(10) + b"\x60\na\x00b\n")


CASES = [
    Case("behavior", "ar", "list", ("t", "file.a"), files=(("file.a", ARCHIVE),),
         expected=b"name\n"),
    Case("behavior", "ar", "print", ("-p", "file.a", "name"), files=(("file.a", ARCHIVE),),
         expected=b"a\x00b"),
]
