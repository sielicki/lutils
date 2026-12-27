# SPDX-License-Identifier: Apache-2.0
"""Compare pr's page headings and padding with GNU pr."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(work, args, data=b"", tz="UTC"):
    env = {**os.environ, "LC_ALL": "C", "TZ": tz}
    env.pop("POSIXLY_CORRECT", None)

    def run(*command):
        result = subprocess.run([*command, *args], cwd=work, input=data, env=env,
                                capture_output=True, timeout=10, check=True)
        return result.stdout, result.stderr

    expected = run("pr")
    actual = run(sys.argv[1], "pr")
    # Stdin uses the current minute. Allow a rollover between invocations.
    if actual != expected and not (data and actual == run("pr")):
        raise AssertionError(f"{args}: {actual!r} != {expected!r}")


with tempfile.TemporaryDirectory() as work:
    check(work, [], b"first\nsecond\n")
    path = Path(work) / "notes"
    path.write_bytes(b"one\ntwo\nthree\n")
    os.utime(path, (946684800, 946684800))
    check(work, ["notes"], tz="EST5")
    check(work, ["-l", "12", "-h", "Summary", "notes"])
    check(work, ["-h", "x" * 80, "notes"])
    check(work, ["-t", "notes"])

    # The two sides of a daylight-saving transition are one second apart.
    for seconds in (1710053999, 1710054000):
        os.utime(path, (seconds, seconds))
        check(work, ["notes"], tz="EST5EDT,M3.2.0,M11.1.0")

    os.utime(path, (-1, -1))
    check(work, ["notes"], tz="IST-5:30")
