# SPDX-License-Identifier: Apache-2.0
"""Check long split sizes and exclusive output creation."""

from pathlib import Path
import subprocess
import sys
import tempfile


def split(work, *args, data, status=0):
    result = subprocess.run(
        [sys.argv[1], "split", *args], cwd=work, input=data, capture_output=True, timeout=10
    )
    assert result.returncode == status and result.stdout == b"", (args, result)
    if status:
        assert result.stderr, (args, result)
    else:
        assert not result.stderr, (args, result)


for options, data, chunks in (
    (("--bytes=2",), b"a\0b\xffc", [b"a\0", b"b\xff", b"c"]),
    (("--bytes", "2"), b"a\nbc", [b"a\n", b"bc"]),
    (("--lines=2",), b"a\n\nb", [b"a\n\n", b"b"]),
    (("--lines", "1"), b"a\nb\n", [b"a\n", b"b\n"]),
):
    with tempfile.TemporaryDirectory() as work:
        split(work, *options, "-", "part-", data=data)
        expected = {"part-a" + c: chunk for c, chunk in zip("abc", chunks)}
        assert {p.name: p.read_bytes() for p in Path(work).iterdir()} == expected
        split(work, *options, "-", "part-", data=b"overwrite", status=1)
        assert (Path(work) / "part-aa").read_bytes() == chunks[0]

with tempfile.TemporaryDirectory() as work:
    for options in (("--bytes=",), ("--lines", "0"), ("--bytes", "bad"), ("--lines",)):
        split(work, *options, data=b"input", status=1)
    assert not list(Path(work).iterdir())
