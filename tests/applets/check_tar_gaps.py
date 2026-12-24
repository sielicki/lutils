"""Compare ordinary extraction with GNU tar and reject unsafe members in a scratch tree."""

import io
from pathlib import Path
import stat
import subprocess
import sys
import tarfile
import tempfile


def archive(name, content=b"hello\n", mode=0o640, kind=tarfile.REGTYPE):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.USTAR_FORMAT) as out:
        member = tarfile.TarInfo(name)
        member.mode = mode
        member.type = kind
        member.size = len(content)
        if kind in (tarfile.SYMTYPE, tarfile.LNKTYPE):
            member.linkname = "hello.txt"
        out.addfile(member, io.BytesIO(content))
    return buf.getvalue()


def extract(command, cwd, *args, data=b"", mask=0o022, status=0):
    result = subprocess.run(
        [*command, "-xf", *args], cwd=cwd, input=data, umask=mask,
        capture_output=True, timeout=10,
    )
    assert result.returncode == status and not result.stdout, result
    assert bool(result.stderr) == bool(status), result


applet = [sys.argv[1], "tar"]
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    work = root / "work"
    for command, directory in [(["tar"], root / "reference"), (applet, work)]:
        directory.mkdir()
        (directory / "archive.tar").write_bytes(archive("hello.txt"))
        extract(command, directory, "archive.tar")
        target = directory / "hello.txt"
        assert target.read_bytes() == b"hello\n"
        assert stat.S_IMODE(target.stat().st_mode) == 0o640

    binary = bytes(range(256)) * 3
    extract(applet, work, "-", "binary", data=archive("binary", binary, 0o7777), mask=0o027)
    assert (work / "binary").read_bytes() == binary
    assert stat.S_IMODE((work / "binary").stat().st_mode) == 0o750

    outside = root / "outside"
    (work / "nested").mkdir()
    (work / "alias").symlink_to(outside)
    before = set(root.rglob("*"))
    for name in ["../outside", str(outside), ".", "..", "./flat", "nested/file",
                 "nested/" + "n" * 100, "hidden\0tail", "control\n", "alias", "hello.txt"]:
        extract(applet, work, "-", data=archive(name, b"replacement"), status=1)
    for kind in [tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.DIRTYPE]:
        extract(applet, work, "-", data=archive("other", b"", kind=kind), status=1)
    extract(applet, work, "-", data=archive("partial")[:514], status=1)
    assert set(root.rglob("*")) == before
    assert (work / "alias").is_symlink() and not outside.exists()
    assert (work / "hello.txt").read_bytes() == b"hello\n"
    assert stat.S_IMODE((work / "hello.txt").stat().st_mode) == 0o640
