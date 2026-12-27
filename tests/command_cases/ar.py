# SPDX-License-Identifier: Apache-2.0
from corpus import Case


def member(field, data):
    header = (field.ljust(16) + b"0".ljust(12) + b"0".ljust(6) * 2 +
              b"100644".ljust(8) + str(len(data)).encode().ljust(10) + b"\x60\n")
    return header + data + (b"\n" if len(data) % 2 else b"")


ARCHIVE = b"!<arch>\n" + member(b"name/", b"a\x00b")
NAMES = (b"!<arch>\n" + member(b"__.SYMDEF/", b"index") +
         member(b"__.SYMDEF SORTED", b"index") + member(b"__.SYMDEF_64/", b"index") +
         member(b"#1/19", b"__.SYMDEF_64 SORTEDindex") +
         member(b"__.SYMDEF.txt/", b"text") + member(b"  name/", b"spaces"))


CASES = [
    Case("behavior", "ar", "list", ("t", "file.a"), files=(("file.a", ARCHIVE),),
         expected=b"name\n"),
    Case("behavior", "ar", "print", ("-p", "file.a", "name"), files=(("file.a", ARCHIVE),),
         expected=b"a\x00b"),
    Case("behavior", "ar", "symbol-names", ("t", "names.a"), files=(("names.a", NAMES),),
         expected=b"__.SYMDEF.txt\n  name\n"),
    Case("behavior", "ar", "literal-names", ("p", "names.a", "__.SYMDEF.txt", "  name"),
         files=(("names.a", NAMES),), expected=b"textspaces"),
]
