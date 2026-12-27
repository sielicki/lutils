# SPDX-License-Identifier: Apache-2.0
from corpus import Case


MODULES = b"foo 16384 1 bar, Live 0x0\nbar 20480 0 - Live 0x0\n"
CASES = [
    Case("behavior", "lsmod", "dependencies", ("--sysroot", "root"),
         files=(("root/proc/modules", MODULES),), expected=MODULES),
    Case("behavior", "lsmod", "empty", ("--sysroot", "root"),
         files=(("root/proc/modules", b""),), expected=b""),
]
