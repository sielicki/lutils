# SPDX-License-Identifier: Apache-2.0
from struct import pack

from command_cases import busybox


LEAD = bytes.fromhex("ed ab ee db 03 00") + bytes(90)
MAGIC = bytes.fromhex("8e ad e8 01")


def package():
    store = bytearray()
    entries = []
    for tag, kind, count, data in (
        (1000, 6, 1, b"demo\0"), (1001, 6, 1, b"1.2\0"), (1002, 6, 1, b"10\0"),
        (1037, 4, 3, pack(">III", 0, 1, 2)), (1116, 4, 3, pack(">III", 1, 0, 2)),
        (1117, 8, 3, b"demo\0demo.conf\0README\0"),
        (1118, 8, 3, b"/etc/\0/usr/bin/\0/usr/share/doc/\0"),
    ):
        entries.append(pack(">IIII", tag, kind, len(store), count))
        store.extend(data)
    main = MAGIC + pack(">III", 0, len(entries), len(store)) + b"".join(entries) + store
    signature = MAGIC + pack(">8I", 0, 1, 4, 1000, 4, 0, 1, len(main))
    return LEAD + signature + bytes(-len(signature) % 8) + main


def query(name, mode):
    return busybox("rpm", name, (mode, "demo.rpm"), files=(("demo.rpm", package()),))


CASES = [
    query("name", "-qp"),
    query("files", "-qpl"),
    query("config", "-qpc"),
    query("docs", "-qpd"),
]
