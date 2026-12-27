# SPDX-License-Identifier: Apache-2.0
import struct

from command_cases import busybox


def leases(written, duration):
    return (("db", struct.pack("!QI4s6s20s2x", written, duration,
                               bytes([192, 0, 2, 5]), bytes.fromhex("aabb00cc01ff"), b"printer")),)


CASES = [
    busybox("dumpleases", "expired", ("-f", "db"), files=leases(1, 60)),
    busybox("dumpleases", "remaining", ("-r", "-f", "db"), files=leases(4000000000, 90061)),
    busybox("dumpleases", "decimal", ("-d", "-f", "db"), files=leases(4000000000, 3600)),
    busybox("dumpleases", "absolute", ("-a", "-f", "db"), files=leases(1600000000, 700000000)),
    busybox("dumpleases", "absolute-seconds", ("-a", "-d", "-f", "db"),
            files=leases(1600000000, 700000000)),
]
