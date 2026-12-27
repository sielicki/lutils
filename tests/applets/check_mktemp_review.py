# SPDX-License-Identifier: Apache-2.0
"""Exercise GNU template errors and private creation in a disposable directory."""

import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    os.chdir(work)
    os.environ.update(LC_ALL="C", TMPDIR=work)

    def run(*args, reference=False, mask=0):
        command = ["mktemp"] if reference else [sys.argv[1], "mktemp"]
        return subprocess.run(
            [*command, *args], umask=mask, capture_output=True, timeout=10
        )

    for args in (
        ("invalid-template",), ("-d", "name.XX.tmp"), ("XXX-last-X",),
        ("dir.XXX/file",), ("missing/XXX",), ("first.XXX", "second.XXX"),
    ):
        expected = run(*args, reference=True)
        actual = run(*args)
        assert actual.returncode == expected.returncode == 1, (actual, expected)
        assert actual.stdout == expected.stdout == b"", (actual, expected)
        assert actual.stderr == expected.stderr, (actual, expected)
        assert not os.listdir(), args

    assert run("-u", "dry.XXX").returncode == 1 and not os.listdir()
    Path("sub").mkdir()
    for args, parent in (
        (("-t", "patchShebangs.XXXXXXXXXX"), Path(work)),
        (("--tmpdir=" + work, "striperr.XXXXXX"), Path(work)),
        (("-p", "sub", "out.XXX"), Path("sub")),
        (("--tmpdir", "sub/entry.XXX"), Path(work, "sub")),
    ):
        result = run(*args)
        assert result.returncode == 0 and not result.stderr, result
        path = Path(os.fsdecode(result.stdout.rstrip(b"\n")))
        assert path.parent == parent and path.is_file(), path
        assert stat.S_IMODE(path.stat().st_mode) == 0o600
    for args in (("-t", "sub/test.XXX"), ("-p",), ("--tmpdir", work + "/abs.XXX")):
        assert run(*args).returncode == 1, args
    for args, pattern, mask, mode in (
        (("sub/XXX.data.XXX.txt",), rb"sub/XXX\.data\.[a-zA-Z0-9]{3}\.txt", 0, 0o600),
        (("-d", "dir.XXXXXXXX"), rb"dir\.[a-zA-Z0-9]{8}", 0, 0o700),
        (("--directory", "--", "-XXX.end"), rb"-[a-zA-Z0-9]{3}\.end", 0o200, 0o500),
    ):
        names = set()
        for _ in range(2):
            result = run(*args, mask=mask)
            assert result.returncode == 0 and not result.stderr, result
            assert re.fullmatch(pattern + rb"\n", result.stdout), result
            path = Path(os.fsdecode(result.stdout[:-1]))
            assert path not in names, path
            names.add(path)
            info = path.lstat()
            assert stat.S_IMODE(info.st_mode) == mode, (path, info)
            if mode == 0o600:
                assert stat.S_ISREG(info.st_mode) and info.st_size == 0, path
            else:
                assert stat.S_ISDIR(info.st_mode) and not list(path.iterdir()), path
