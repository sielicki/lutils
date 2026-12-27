# SPDX-License-Identifier: Apache-2.0
"""Compare dd input record skipping on pipes and disposable files."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(command, *args):
    return subprocess.run(
        [*command, *args], cwd=work, input=b"ab\x00defghi",
        capture_output=True, timeout=10,
    )


reference = ["dd"]
applet = [sys.argv[1], "dd"]
with tempfile.TemporaryDirectory() as work:
    for operands in [
        ["bs=2", "skip=0", "count=1"],
        ["skip=1", "bs=2", "count=2"],
        ["bs=4", "skip=2"],
        ["bs=4", "skip=99"],
        ["bs=3", "skip=1", "count=0"],
    ]:
        expected = run(reference, *operands, "status=none")
        actual = run(applet, *operands, "status=none")
        assert expected.returncode == 0, expected
        assert (actual.returncode, actual.stdout, actual.stderr) == (
            0, expected.stdout, expected.stderr
        ), actual

    Path(work, "in").write_bytes(bytes(512) + b"tail")
    for command, name in [(reference, "ref"), (applet, "out")]:
        result = run(command, "if=in", f"of={name}", "skip=1", "count=1")
        assert result.returncode == 0 and not result.stdout, result
        assert result.stderr.splitlines()[:2] == [
            b"0+1 records in", b"0+1 records out"
        ], result
    assert Path(work, "out").read_bytes() == Path(work, "ref").read_bytes() == b"tail"

    for invalid in ["skip=", "skip=-1", f"skip={2**64}", "bs=0", "bs=16777217"]:
        result = run(applet, "of=new", invalid, "status=none")
        assert result.returncode == 1 and result.stderr, result
        assert not Path(work, "new").exists()

    result = run(applet, "of=out", "skip=1", "bs=2", "status=none")
    assert result.returncode == 1 and result.stderr, result
    assert Path(work, "out").read_bytes() == b"tail"
