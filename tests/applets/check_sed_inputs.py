# SPDX-License-Identifier: Apache-2.0
"""Compare script sources, record framing and per-file cycles with GNU sed."""

import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile


command = [sys.argv[1], "sed"]


def check(args, data=b"", **files):
    def run(exe):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name, contents in files.items():
                (root / name).write_bytes(contents)
            result = subprocess.run([*exe, *args], cwd=root, input=data, capture_output=True, timeout=5)
            assert (result.returncode, result.stderr) == (0, b""), (args, result)
            return result.stdout, {p.name: p.read_bytes() for p in root.iterdir()}

    expected = run(["/usr/bin/sed"])
    actual = run(command)
    assert actual == expected, (args, expected, actual)


check(["-z", "s/^/x/"], b"a\0b\0")
check(["--null-data", "s/^/x/"], b"one\ntwo\0\0three")
check(["-nz", "2,$p"], b"\0\0abc\nxyz\0end")
check(["-z", "s/$/!/", "input"], input=b"a" * 65535 + b"\0b\0c")
check(["-zi.bak", "-f", "script", "input"], script=b"s/a/A/\n", input=b"a\nb\0\0a")
check(["-f", "script", "a"], script=b"# comment\ns/a/A/\n", a=b"a 1\nb 2\n")
check(["--file=first", "-e", "s/b/c/", "-fsecond"], b"a\n", first=b"s/a/b/", second=b"s/c/d/")
check(["-f", "script", "infile"], script=b"#n\n2p\n", infile=b"a\nb\n")
check(["-e", "#n\n2p"], b"a\nb\n")
check(["-e", "1p", "-f", "script"], b"a\nb\n", script=b"#n\n2p\n")
check(["--file", "-", "infile"], b"#n\n2p\n", infile=b"a\nb\n")
check(["-s", "-n", "1p", "a", "b"], a=b"a\nb\n", b=b"c\nd\n")
check(["--separate", "-n", "$p", "a", "b"], a=b"a\nb\n", b=b"c\nd\n")
check(["-n", "$p", "a", "empty"], a=b"a\nb\n", empty=b"")
check(["-s", "-n", "/start/,/end/p", "a", "b"], a=b"start\n", b=b"hidden\nend\n")

check(["1q;$p", "first", "missing"], first=b"first\n")

# Compilation of every script must finish before any in-place write.
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    (root / "input").write_bytes(b"unchanged\n")
    (root / "broken").write_bytes(b"s/unterminated")
    for script in ("broken", "missing"):
        result = subprocess.run([*command, "-i.bak", "-e", "d", "-f", script, "input"],
                                cwd=root, capture_output=True, timeout=5)
        assert result.returncode and result.stderr and not result.stdout, result
        assert (root / "input").read_bytes() == b"unchanged\n"
        assert not (root / "input.bak").exists()

# Quit without waiting for the writer to close or finish another record.
for args, data, expected in [
    (["-u", "1q;$p"], b"first\n", b"first\n"),
    (["-z", "q"], b"first\0", b"first\0"),
    (["-u", "$!q"], b"first\ns", b"first\n"),
]:
    with subprocess.Popen([*command, *args], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as proc:
        try:
            proc.stdin.write(data)
            proc.stdin.flush()
            assert proc.wait(timeout=5) == 0, proc.stderr.read()
            assert proc.stdout.read() == expected and not proc.stderr.read()
        finally:
            if proc.poll() is None:
                proc.kill()

# -u must leave input after q available to the next reader of the same pipe.
read_fd, write_fd = os.pipe()
with os.fdopen(read_fd, "rb") as source:
    with os.fdopen(write_fd, "wb") as writer:
        writer.write(b"first\nsecond\n")
    result = subprocess.run([*command, "-u", "q"], stdin=source, capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (0, b"first\n", b""), result
    assert source.read() == b"second\n"

# Verify that output arrives while the writer and sed are both still alive.
with subprocess.Popen([*command, "--unbuffered", "s/a/b/"], stdin=subprocess.PIPE,
                      stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
    try:
        proc.stdin.write(b"a\n")
        proc.stdin.flush()
        assert select.select([proc.stdout], [], [], 5)[0], "sed did not flush a complete line"
        assert os.read(proc.stdout.fileno(), 2) == b"b\n"
        assert proc.poll() is None
        assert proc.communicate(timeout=5) == (b"", b"") and proc.returncode == 0
    finally:
        if proc.poll() is None:
            proc.kill()
