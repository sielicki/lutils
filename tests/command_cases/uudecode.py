# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("uudecode", "classic", ("-o", "-"), stdin=b"begin 644 x\n#86)C\n`\nend\n"),
    busybox("uudecode", "padded", ("-o", "-"), stdin=b"begin 644 x\r\n!80``\r\n`\r\nend\r\n"),
    busybox("uudecode", "base64-padding", ("-o", "-"), stdin=b"begin-base64 644 x\nQQ==\n====\n"),
    busybox("uudecode", "stored-mode", ("source",),
            files=(("source", b"preamble\nbegin-base64 751 file name\nAP9B\n====\n"),)),
    busybox("uudecode", "no-header", ("-o", "-"), stdin=b"nothing here\n"),
]
