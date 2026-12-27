# SPDX-License-Identifier: Apache-2.0
"""Compare implicit conjunction of repeated predicates with GNU find."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args):
    def run(*command):
        return subprocess.run([*command, ".", *args], cwd=work, capture_output=True, timeout=5)

    expected = run("find")
    actual = run(sys.argv[1], "find")
    assert expected.returncode == actual.returncode == 0, (expected, actual)
    assert expected.stdout == actual.stdout, (expected, actual)
    assert expected.stderr == actual.stderr == b"", (expected, actual)


with tempfile.TemporaryDirectory() as work:
    for name in ("alpha.txt", "alpha.log", "beta.txt"):
        (Path(work) / name).touch()
    (Path(work) / "archive.txt").mkdir()

    check("-name", "a*", "-type", "f", "-name", "*.txt", "-print0")
    check("-name", "*.txt", "-name", "a*", "-type", "f")
    check("-name", "*.log", "-name", "*.txt")
    check("-type", "f", "-type", "d")
    check("-type", "d", "-name", "*.txt", "-type", "d")
