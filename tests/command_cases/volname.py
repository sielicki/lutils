# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("volname", "iso-padded", ("cd.iso",),
            files=(("cd.iso", bytes(32808) + b"INSTALL_01".ljust(32) + b"extra"),)),
    busybox("volname", "full-width", ("cd.iso",),
            files=(("cd.iso", bytes(32808) + b"0123456789abcdef" * 2),)),
    busybox("volname", "nul", ("cd.iso",),
            files=(("cd.iso", bytes(32808) + b"VOL" + bytes(29)),)),
]
