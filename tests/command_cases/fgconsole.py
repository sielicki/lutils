# SPDX-License-Identifier: Apache-2.0
from corpus import Case


CASES = [
    Case("behavior", "fgconsole", "active-tty", ("--sysroot", "root"),
         files=(("root/sys/class/tty/tty0/active", b"tty12\n"),), expected=b"12\n"),
]
