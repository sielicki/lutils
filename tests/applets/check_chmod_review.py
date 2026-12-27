# SPDX-License-Identifier: Apache-2.0
"""Check chmod's option boundary and validate modes before changing any files."""

from pathlib import Path
import stat
import subprocess
import sys
import tempfile


def run(command, *args):
    with tempfile.TemporaryDirectory() as work:
        files = [Path(work, name) for name in ("input", "-R", "--", "--help")]
        for path in files:
            path.touch()
            path.chmod(0o600)
        result = subprocess.run(
            [*command, *args], cwd=work, capture_output=True, timeout=5,
        )
        modes = [stat.S_IMODE(path.stat().st_mode) for path in files]
        return result.returncode, result.stdout, result.stderr, modes


applet = [sys.argv[1], "chmod"]
for args in (
    ("--", "0640", "input", "-R", "--", "--help"),
    ("640", "--", "input", "-R", "--", "--help"),
):
    expected = run(["chmod"], *args)
    assert expected == (0, b"", b"", [0o640] * 4), expected
    actual = run(applet, *args)
    assert actual == expected, (args, actual, expected)

for args in (
    ("--", "648", "input", "-R"),
    ("--", "10000", "input", "-R"),
    ("--", "a+!", "input", "-R"),
    ("640", "input", "-Q"),
):
    status, stdout, stderr, modes = run(applet, *args)
    assert status == 1 and not stdout and stderr, (args, status, stdout, stderr)
    assert modes == [0o600] * 4, (args, modes)


with tempfile.TemporaryDirectory() as work:
    root = Path(work, "src")
    root.mkdir()
    script = root / "file"
    script.touch()
    script.chmod(0o6555)
    other = Path(work, "outside")
    other.touch()
    other.chmod(0o444)
    (root / "link").symlink_to("../outside")
    subprocess.run([*applet, "-R", "u+w,u-s,g-s", "--", root], check=True)
    assert stat.S_IMODE(script.stat().st_mode) == 0o755
    assert stat.S_IMODE(other.stat().st_mode) == 0o444
