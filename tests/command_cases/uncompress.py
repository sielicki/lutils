# SPDX-License-Identifier: Apache-2.0
from corpus import Case


def packed(codes, bits=9):
    data = sum(code << (index * bits) for index, code in enumerate(codes))
    return data.to_bytes((bits * len(codes) + 7) // 8, "little")


HEADER = b"\x1f\x9d\x90"
SAMPLE = HEADER + packed([65, 66, 257, 259])
RESET = HEADER + packed([65, 256]).ljust(9, b"\0") + packed([66, 257])
WIDE = HEADER + packed(range(256)) + packed([1, 255, 257], 10)
CASES = [
    Case("behavior", "uncompress", "dictionary", stdin=SAMPLE, expected=b"ABABABA"),
    Case("behavior", "uncompress", "reset", ("-c", "a.Z"), files=(("a.Z", RESET),),
         expected=b"ABBB"),
    Case("behavior", "uncompress", "wider", stdin=WIDE, expected=bytes(range(256)) + b"\1\xff\0\1"),
]
