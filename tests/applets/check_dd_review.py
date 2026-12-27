# SPDX-License-Identifier: Apache-2.0
"""Compare dd input record skipping on pipes and disposable files."""

import os
from pathlib import Path
import socket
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

    # Datagram boundaries force a short first read without timing assumptions.
    for flags, expected in [
        ([], b"ab"),
        (["conv=sync"], b"ab\0\0"),
        (["iflag=fullblock"], b"abcd"),
    ]:
        for command in (reference, applet):
            reader, writer = socket.socketpair(type=socket.SOCK_DGRAM)
            with reader, writer:
                writer.send(b"ab")
                writer.send(b"cd")
                result = subprocess.run(
                    [*command, "bs=4", "count=1", "status=none", *flags], cwd=work,
                    stdin=reader, capture_output=True, timeout=10,
                )
                assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result

    for operands in [
        ["seek=2", "obs=2", "count=0"],
        ["seek=9", "bs=1", "count=0", "conv=notrunc"],
        ["ibs=3", "obs=5", "count=2"],
        ["ibs=5", "obs=3", "conv=sync"],
        ["bs=2", "obs=4", "ibs=1", "count=2"],
    ]:
        results = []
        for command, name in [(reference, "ref"), (applet, "out")]:
            path = Path(work, name)
            path.write_bytes(b"012345")
            result = run(command, "if=in", f"of={name}", *operands, "status=noxfer")
            assert result.returncode == 0 and not result.stdout, result
            results.append((result.stderr, path.read_bytes()))
        assert results[0] == results[1], (operands, results)

    # A failed validation must never clobber a target or create a referent.
    source = Path(work, "in")
    source.write_bytes(b"unchanged")
    target = Path(work, "target")
    target.write_bytes(b"protected")
    Path(work, "alias").symlink_to("target")
    Path(work, "dangling").symlink_to("absent")
    os.mkfifo(Path(work, "fifo"))
    for name in ["in", "alias", "dangling", "fifo"]:
        result = run(applet, "if=in", f"of={name}", "seek=1", "status=none")
        assert result.returncode == 1 and result.stderr, result
        assert source.read_bytes() == b"unchanged"
        assert not Path(work, "absent").exists()
        assert target.read_bytes() == b"protected"
    Path(work, "hard").hardlink_to(target)
    result = run(applet, "if=in", "of=hard", "conv=notrunc", "status=none")
    assert result.returncode == 1 and target.read_bytes() == b"protected", result

    for invalid in ["seek=-1", "seek=1E", "ibs=0", "obs=17M", "conv=sync,bad", "iflag=bad"]:
        result = run(applet, "if=in", "of=new", invalid, "status=none")
        assert result.returncode == 1 and result.stderr, result
        assert not Path(work, "new").exists()
