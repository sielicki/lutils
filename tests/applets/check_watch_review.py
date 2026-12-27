# SPDX-License-Identifier: Apache-2.0
"""Reject invalid watch intervals before launching any command."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(args, cwd, delay=None):
    env = {**os.environ, "LC_ALL": "C"}
    env.pop("WATCH_INTERVAL", None)
    if delay is not None:
        env["WATCH_INTERVAL"] = delay
    result = subprocess.run(
        args, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
        capture_output=True, text=True, timeout=5,
    )
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as directory:
    marker = Path(directory) / "executed"
    for options, delay in [
        (["-n", "invalid"], None),
        (["--interval", "1m"], None),
        (["-n2s"], None),
        (["--interval=1h"], None),
        (["-n", "1"], "bad"),
    ]:
        args = ["-x", *options, "touch", marker.name]
        expected = run(["watch", *args], directory, delay)
        assert expected[0] == 1 and expected[1] == "" and expected[2], expected
        assert not marker.exists(), options
        actual = run([sys.argv[1], "watch", "--count", "1", *args], directory, delay)
        assert not marker.exists(), options
        assert actual == expected, (options, actual, expected)

    # A single run shows the selected interval without waiting for it.
    for options, millis in [
        ([], 250),
        (["--interval=1,5"], 1500),
        (["-n.1255"], 126),
        (["-n", "-1"], 100),
        (["-n", "9999999999"], 2678400000),
    ]:
        args = [sys.argv[1], "watch", "--count", "1", *options, "true"]
        actual = run(args, directory, "0.25")
        assert actual == (0, f"Every {millis}ms: true\n", ""), (options, actual)
