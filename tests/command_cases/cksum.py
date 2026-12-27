# SPDX-License-Identifier: Apache-2.0
"""Compare raw stdout byte for byte with GNU cksum."""
from corpus import Case


def gnu(name, *args, **fixtures):
    return Case("gnu", "cksum", name, args, **fixtures)


CASES = [
    gnu("raw-sha256", "--raw", "-a", "sha256",
        stdin=b"beta 10\nalpha 2\nalpha 1\nalpha 1\n"),
    gnu("raw-default", "--raw"),
    gnu("raw-sha2-length", "--algorithm=sha2", "-l384", "--raw", "-", stdin=b"abc"),
    gnu("raw-file", "-amd5", "data", "--raw", "--zero", "--tag",
        files=(("data", b"\0\xffa"),)),
    gnu("raw-untagged", "--raw", "--untagged", "--text", "-asha1", stdin=b"abc"),
    gnu("raw-operand", "--raw", "-asha512", "--", "--raw", files=(("--raw", b"abc"),)),
    gnu("literal-raw", "--", "--raw", files=(("--raw", b"abc"),)),
    gnu("raw-multiple", "--raw", "-asha256", "one", "two", files=(("one", b"first"),)),
    gnu("raw-multiple-default", "--raw", "-", "-"),
    gnu("raw-base64", "--base64", "-asha256", "--raw"),
    gnu("raw-check", "--raw", "--check", "list",
        files=(("data", b"abc"), ("list", b"MD5 (data) = 900150983cd24fb0d6963f7d28e17f72\n"))),
    gnu("raw-check-legacy", "--raw", "-c", "-acrc"),
]

for algorithm in ("bsd", "sysv", "crc", "crc32b", "sha224"):
    CASES.append(gnu(f"raw-{algorithm}", "--raw", "-a", algorithm, stdin=b"123456789"))
