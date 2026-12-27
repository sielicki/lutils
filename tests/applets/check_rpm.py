# SPDX-License-Identifier: Apache-2.0
"""RPM queries reject out-of-store reads and malformed tables before printing."""
from struct import pack
import subprocess
import sys


def query(mode, entries, store):
    lead = bytes.fromhex("ed ab ee db 03 00") + bytes(90)
    magic = bytes.fromhex("8e ad e8 01")
    signature = magic + bytes(12)
    main = magic + pack(">III", 0, len(entries), len(store))
    index = b"".join(pack(">IIII", *entry) for entry in entries)
    # Payload zeros must never complete a string or integer in the store.
    rpm = lead + signature + main + index + store + bytes(4)
    return subprocess.run([sys.argv[1], "rpm", mode, "-"], input=rpm,
                          capture_output=True, timeout=5)


def reject(result, diagnostic):
    assert result.returncode == 1 and not result.stdout and diagnostic in result.stderr, result


# Store the version and release before the name so only its terminator is missing.
version = [(1001, 6, 0, 1), (1002, 6, 2, 1)]
store = b"1\x002\x00abc"
name = (1000, 6, 4, 1)
valid = query("-qp", [name, *version], store + b"\0")
assert (valid.returncode, valid.stdout, valid.stderr) == (0, b"abc-1-2\n", b""), valid
reject(query("-qp", [name, *version], store), b"unterminated RPM string")
for bad in [(1000, 6, 7, 1), (1000, 6, 4, 0xffffffff), (1000, 8, 4, 1)]:
    reject(query("-qp", [bad, *version], store), b"bad RPM tag 1000")

# A bad second directory index must not leak the first line of a file list.
entries = [(1037, 4, 0, 2), (1116, 4, 8, 2), (1117, 8, 16, 2), (1118, 8, 20, 1)]
store = pack(">IIII", 0, 0, 0, 1) + b"a\0b\0/\0"
reject(query("-qpl", entries, store), b"invalid RPM directory index")
reject(query("-qpl", entries[1:], store), b"inconsistent RPM file tables")
reject(query("-qpl", [(1037, 4, len(store) - 7, 2), *entries[1:]], store), b"bad RPM tag 1037")
