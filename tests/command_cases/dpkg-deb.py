# SPDX-License-Identifier: Apache-2.0
import gzip
from io import BytesIO
import lzma
import tarfile

from command_cases import busybox
from corpus import Case


def member(name, data):
    fields = (name, b"0", b"0", b"0", b"100644", str(len(data)).encode())
    widths = (16, 12, 6, 6, 8, 10)
    header = b"".join(field.ljust(width) for field, width in zip(fields, widths))
    return header + b"\x60\n" + data + b"\n" * (len(data) % 2)


def archive(name, content):
    out = BytesIO()
    with tarfile.open(fileobj=out, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        entry = tarfile.TarInfo(name)
        entry.size = len(content)
        tar.addfile(entry, BytesIO(content))
    return out.getvalue()


LEAD = b"!<arch>\n" + member(b"debian-binary", b"2.0\n")
CONTROL = archive("./control", b"Package: example\nVersion: 1.0\nArchitecture: all\n")
DATA = archive("./usr/share/example", b"\x00\xff\n")


def field(name, suffix, content):
    deb = LEAD + member(b"control.tar" + suffix, content) + member(b"data.tar", DATA)
    return busybox("dpkg-deb", name, ("-f", "demo.deb"), files=(("demo.deb", deb),))


RAW = LEAD + member(b"control.tar", CONTROL) + member(b"data.tar", DATA)
CASES = [
    field("gzip", b".gz", gzip.compress(CONTROL, mtime=0)),
    field("xz", b".xz", lzma.compress(CONTROL, preset=0)),
    Case("behavior", "dpkg-deb", "control", ("--ctrl-tarfile", "-"), stdin=RAW, expected=CONTROL),
    Case("behavior", "dpkg-deb", "data", ("--fsys-tarfile", "-"), stdin=RAW, expected=DATA),
]
