# SPDX-License-Identifier: Apache-2.0
"""Compare last's database selection and option errors with util-linux."""

from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def run(*args):
    p = subprocess.run(args, cwd=work, capture_output=True, timeout=5)
    return p.returncode, p.stdout, p.stderr


with tempfile.TemporaryDirectory() as work:
    name = "-login records"
    path = Path(work, name)
    # Two private Linux x86-64 USER_PROCESS entries, oldest first.
    records = b"".join(
        struct.pack("<h6x32s4x32s308x", 7, tty, user)
        for tty, user in [(b"tty1", b"alice"), (b"tty2", b"bob")]
    )
    path.write_bytes(records)

    for args in [
        ("-f", "missing-utmp"),
        ("-fmissing file",),
        ("--file", "--help"),
        ("--file=missing/subdir",),
        ("--file=",),
        ("-f",),
        ("--file",),
        ("-f", name, "-n"),
        ("--file", name, "--limit"),
    ]:
        expected = run("last", *args)
        assert expected[0] == 1 and not expected[1] and expected[2], (args, expected)
        actual = run(sys.argv[1], "last", *args)
        assert actual == expected, (args, actual, expected)

    # On Linux, opening a directory succeeds and the subsequent read fails.
    assert run(sys.argv[1], "last", "-f", ".") == (1, b"", b"last: cannot read .\n")

    for args in [("-f" + name,), ("--file", name), ("--file=" + name,)]:
        status, out, err = run(sys.argv[1], "last", *args, "-n1")
        assert status == 0 and not err, (args, status, err)
        assert len(out.splitlines()) == 1 and out.startswith(b"bob\ttty2\t"), (args, out)
    assert path.read_bytes() == records
    assert list(Path(work).iterdir()) == [path]
