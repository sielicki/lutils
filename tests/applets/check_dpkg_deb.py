# SPDX-License-Identifier: Apache-2.0
"""Only exact regular files in a single control archive supply package metadata."""

from io import BytesIO
import subprocess
import sys
import tarfile


def member(name, data):
    header = b"%-16s%-12d%-6d%-6d%-8o%-10d\x60\n" % (name, 0, 0, 0, 0o100644, len(data))
    return header + data + b"\n" * (len(data) % 2)


def control(name, kind=tarfile.REGTYPE):
    buf = BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        entry = tarfile.TarInfo(name)
        entry.type = kind
        if kind in (tarfile.SYMTYPE, tarfile.LNKTYPE):
            entry.linkname = "elsewhere"
        data = b"Package: example\n" if kind == tarfile.REGTYPE else b""
        entry.size = len(data)
        tar.addfile(entry, BytesIO(data))
    return member(b"control.tar", buf.getvalue())


def check(archives, output=b"", error=b"", version=b"2.0\n"):
    package = b"!<arch>\n" + member(b"debian-binary", version) + archives
    result = subprocess.run([sys.argv[1], "dpkg-deb", "--field", "-"],
                            input=package, capture_output=True, timeout=5)
    expected = (1 if error else 0, output, error)
    assert (result.returncode, result.stdout, result.stderr) == expected, result


for path in ("control", "./control"):
    check(control(path), output=b"Package: example\n")
    for kind in (tarfile.DIRTYPE, tarfile.LNKTYPE, tarfile.SYMTYPE):
        check(control(path, kind), error=b"dpkg-deb: control: not in archive\n")
    check(control(path + "/child"), error=b"dpkg-deb: control: not in archive\n")
check(control("control") * 2, error=b"dpkg-deb: duplicate control.tar archive\n")
check(b"", error=b"dpkg-deb: missing control.tar archive\n")
check(control("control"), version=b"1.0\n", error=b"dpkg-deb: expected Debian package version 2.0\n")
