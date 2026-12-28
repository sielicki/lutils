# SPDX-License-Identifier: Apache-2.0
"""Compare inetd-style downloads with the BusyBox daemon."""

from command_cases import busybox


def download(name, data):
    script = []
    request = b"\0\1image\0octet\0"
    for pos in range(0, len(data) + 1, 512):
        number = (pos // 512 + 1).to_bytes(2, "big")
        script.append((request, b"\0\3" + number + data[pos:pos + 512]))
        request = b"\0\4" + number
    script.append((request, None))
    return busybox("tftpd", name, ("-r",), files=(("image", data),), inetd=tuple(script))


CASES = [
    download("empty", b""),
    download("exact", bytes(range(256)) * 2),
    download("multiple", bytes(range(256)) * 5 + b"\0tail"),
]
