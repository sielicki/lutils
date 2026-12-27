# SPDX-License-Identifier: Apache-2.0
"""Compare cat option prefixes and diagnostics with GNU cat."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(command, *args):
    result = subprocess.run(
        [*command, *args], cwd=root, input=b"a\t\x01\n\n\nb\n", capture_output=True, timeout=5,
    )
    return result.returncode, result.stdout, result.stderr


applet = [sys.argv[1], "cat"]
with tempfile.TemporaryDirectory() as root:
    Path(root, "--show-a").write_bytes(b"literal\tfile\n")
    for args in [
        ("--number",),
        ("--number-n", "-n", "--sq"),
        ("-", "--show-a"),
        ("--show-e", "--show-t", "--show-n"),
        ("--", "--show-a"),
        ("--num",),
        ("--show",),
        ("--show-t=",),
        ("--number=2",),
        ("--bogus", "--help"),
        ("-nh", "--version"),
    ]:
        expected = run(["cat"], *args)
        actual = run(applet, *args)
        assert actual == expected, (args, actual, expected)

    # Help and version identify the implementation. Check their own full spellings.
    for short, full in [("--he", "--help"), ("--ver", "--version")]:
        expected = run(applet, full)
        actual = run(applet, short, "--bogus")
        assert expected[0] == 0 and expected[1] and actual == expected, (short, actual, expected)
