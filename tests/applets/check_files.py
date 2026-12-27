# SPDX-License-Identifier: Apache-2.0
"""Exercise file and process applets in a disposable working directory."""

import io
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import tempfile
import uuid


binary = Path(sys.argv[1]).resolve()


def run(*args, data=b"", status=0):
    result = subprocess.run([binary, *args], input=data, capture_output=True, timeout=10)
    assert result.returncode == status, (args, result)
    return result.stdout


with tempfile.TemporaryDirectory() as work:
    os.chdir(work)

    Path("input").write_bytes(b"abcd")
    for applet in ("dir", "vdir"):
        assert run(applet, "-1", ".") == b"input\n"
    assert run("vdir", ".").split() == [
        b"1", b"4", str(int(Path("input").stat().st_mtime)).encode(), b"input",
    ]
    run("ln", "input", "second")
    assert run("dir", ".") == b"input   second\n"
    assert Path("input").samefile("second")
    Path("alias").symlink_to("input")
    assert run("readlink", "-f", "alias") == os.fsencode(Path("input").resolve()) + b"\n"

    assert re.fullmatch(rb"[0-9a-f]{32}\n", run("mcookie"))
    assert uuid.UUID(run("uuidgen").decode().strip()).version == 4
    name = run("uuidgen", "--namespace", "@dns", "--name", "example.com", "--md5")
    assert uuid.UUID(name.decode().strip()) == uuid.uuid3(uuid.NAMESPACE_DNS, "example.com")
    for opts in ((), ("-d",)):
        path = Path(os.fsdecode(run("mktemp", *opts).rstrip(b"\n")))
        assert path.stat().st_mode & 0o077 == 0
        if opts:
            path.rmdir()
        else:
            path.unlink()
    assert run("tty", status=1) == b"not a tty\n"
    assert run("nologin", status=1) == b"This account is currently not available.\n"

    assert run("env", "-i", "A=b=c") == b"A=b=c\n"
    assert run("env", "-i", "A=changed", "/bin/sh", "-c", 'printf "%s" "$A"') == b"changed"
    assert run("timeout", "1", "/bin/sh", "-c", "printf ok") == b"ok"
    run("timeout", "0.1", "/bin/sh", "-c", "sleep 2", status=124)
    assert run("xargs", "-n", "2", data=b"a 'b c' d\n") == b"a b c\nd\n"
    assert run("xargs", "-0", "printf", "[%s]", data=b"a b\0c\0") == b"[a b][c]"

    run("touch", "new")
    assert Path("new").read_bytes() == b""
    old = 946684800
    for options in ((), ("-c",), ("--no-create",)):
        os.utime("input", (old, old))
        run("touch", *options, "input")
        metadata = Path("input").stat()
        assert metadata.st_atime > old and metadata.st_mtime > old
        assert Path("input").samefile("second")
        assert Path("input").read_bytes() == b"abcd"
    run("touch", "-c", "absent")
    assert not Path("absent").exists()
    Path("dangling").symlink_to("target")
    run("touch", "--no-create", "dangling")
    assert not Path("target").exists()
    run("touch", "dangling")
    assert Path("dangling").is_symlink() and Path("target").read_bytes() == b""
    Path("folder").mkdir()
    os.utime("folder", (old, old))
    run("touch", "-c", "folder")
    assert Path("folder").stat().st_mtime > old
    run("install", "-d", "stage/bin")
    run("install", "input", "stage/bin")
    installed = Path("stage/bin/input")
    assert installed.read_bytes() == b"abcd" and installed.stat().st_mode & 0o777 == 0o755
    run("truncate", "-s", "0", "alias", status=1)
    run("truncate", "-s", "0", "second", status=1)
    run("shred", "-n", "1", "alias", status=1)
    run("shred", "-n", "1", "second", status=1)
    run("install", "new", "input", status=1)
    assert Path("input").read_bytes() == b"abcd"
    run("truncate", "-s", "3", "fresh")
    assert Path("fresh").read_bytes() == bytes(3)
    run("truncate", "-s", "2", installed)
    assert installed.read_bytes() == b"ab"
    run("truncate", "-s", "5", installed)
    assert installed.read_bytes() == b"ab\0\0\0"
    run("shred", "-n", "1", "-x", "-z", installed)
    assert installed.read_bytes() == bytes(5)

    assert run("find", "stage", "-name", "in*", "-type", "f", "-print0") == b"stage/bin/input\0"
    assert run("find", "stage", "-maxdepth", "1", "-type", "f") == b""
    assert run("du", "-sb", "input") == b"4\tinput\n"
    assert run("stat", "-c", "%s %n %h", "input") == b"4 input 2\n"
    run("updatedb", "-U", "stage", "-o", "paths.db")
    assert Path("paths.db").stat().st_mode & 0o077 == 0
    run("updatedb", "-U", "stage", "-o", "paths.db", status=1)
    assert run("locate", "-d", "paths.db", "bin/input") == os.fsencode(installed.resolve()) + b"\n"
    run("locate", "-d", "paths.db", "no-such-entry", status=1)

    assert run("dd", "bs=2", "count=2", "status=none", data=b"\0bcdef") == b"\0bcd"
    run("dd", "if=input", "of=dup", "status=none")
    run("dd", "of=dup", "status=none", data=b"oops", status=1)
    assert Path("dup").read_bytes() == b"abcd"
    run("split", "-b", "2", "-", data=b"abcde")
    run("split", "-", data=b"oops", status=1)
    assert [Path("xa" + c).read_bytes() for c in "abc"] == [b"ab", b"cd", b"e"]
    assert run("csplit", "-", "/^b/", data=b"a\nb\nc") == b"2\n3\n"
    run("csplit", "-", "2", data=b"oops\nno", status=1)
    assert Path("xx00").read_bytes() == b"a\n"
    assert Path("xx01").read_bytes() == b"b\nc"

    with tarfile.open("example.tar", "w", format=tarfile.USTAR_FORMAT) as archive:
        info = tarfile.TarInfo("inside")
        info.size = 3
        archive.addfile(info, io.BytesIO(b"a\0b"))
    assert run("tar", "-tf", "example.tar") == b"inside\n"
    assert run("tar", "-xOf", "example.tar", "inside") == b"a\0b"
    Path("left").write_bytes(b"L\nb\nc\n")
    Path("base").write_bytes(b"a\nb\nc\n")
    Path("right").write_bytes(b"a\nb\nR\n")
    assert run("diff3", "-m", "left", "base", "right") == b"L\nb\nR\n"
    Path("right").write_bytes(b"R\nb\nc\n")
    conflicts = run("diff3", "-m", "left", "base", "right", status=1)
    assert conflicts == b"<<<<<<< left\nL\n||||||| base\na\n=======\nR\n>>>>>>> right\nb\nc\n"
