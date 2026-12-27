# SPDX-License-Identifier: Apache-2.0
"""Linux utmp fixtures. Only the type and PID fields are needed here."""
import platform
import struct

from command_cases import busybox


def record(kind, current, previous=0):
    size = 400 if platform.machine() == "aarch64" else 384
    data = bytearray(size)
    struct.pack_into("=hxxi", data, 0, kind, current + previous * 256)
    return bytes(data)


BOOT = record(2, 0)
FIRST = record(1, ord("3"))
CHANGE = record(1, ord("5"), ord("3"))
CASES = [
    busybox("runlevel", "initial", ("utmp",), files=(("utmp", FIRST),)),
    busybox("runlevel", "first-change", ("utmp",), files=(("utmp", BOOT + CHANGE + FIRST),)),
    busybox("runlevel", "truncated", ("utmp",), files=(("utmp", BOOT + CHANGE[:8]),)),
    busybox("runlevel", "missing", ("absent",)),
]
