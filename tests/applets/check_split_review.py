# SPDX-License-Identifier: Apache-2.0
"""Check split across read boundaries and fail early on an output collision."""

from pathlib import Path
import subprocess
import sys
import tempfile


CHUNK = 64 * 1024
LUTILS = [sys.argv[1], "split"]


def parts(command, options, data):
    with tempfile.TemporaryDirectory() as work:
        result = subprocess.run(
            [*command, *options, "-", "part-"], cwd=work, input=data,
            capture_output=True, timeout=10,
        )
        assert (result.returncode, result.stdout, result.stderr) == (0, b"", b""), result
        return {p.name: p.read_bytes() for p in Path(work).iterdir()}


binary = bytes(range(256)) * (3 * CHUNK // 256)
for options, data in (
    (["-b", str(CHUNK)], binary),
    (["-b", str(CHUNK + 1)], binary),
    (["-l", "2"], b"a\n" + b"x" * (CHUNK - 3) + b"\n\n" + b"\xff\0" * CHUNK + b"\nlast"),
    (["-l", "1"], b""),
):
    assert parts(LUTILS, options, data) == parts(["split"], options, data), options


with tempfile.TemporaryDirectory() as work, tempfile.TemporaryFile() as source:
    # A failure writing the second part must not drain the rest of stdin.
    source.write(binary)
    source.seek(0)
    existing = Path(work) / "xab"
    existing.write_bytes(b"keep")
    result = subprocess.run(
        [*LUTILS, "-b", str(CHUNK)], cwd=work, stdin=source,
        capture_output=True, timeout=10,
    )
    assert result.returncode == 1 and result.stderr and not result.stdout, result
    assert source.tell() < len(binary)
    assert (Path(work) / "xaa").read_bytes() == binary[:CHUNK]
    assert existing.read_bytes() == b"keep"
