# SPDX-License-Identifier: Apache-2.0
"""Compare env's unset handling and command boundary with GNU env."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(args, status=0):
    def run(command):
        return subprocess.run(
            [*command, *args], capture_output=True, timeout=5,
            env={"PATH": "/usr/bin:/bin", "LC_ALL": "C", "DROP": "old", "KEEP": "yes"},
        )

    reference = run(["env"])
    # Bypass the shell driver, which may add PWD or reorder the environment.
    actual = run([Path(sys.argv[1]).parent / "bin" / "env"])
    assert reference.returncode == actual.returncode == status, (reference, actual)
    assert (reference.stdout, reference.stderr) == (actual.stdout, actual.stderr), (reference, actual)


with tempfile.TemporaryDirectory() as work:
    marker = Path(work) / "ran"
    for options in (["-u", ""], ["--unset", "BAD=NAME"], ["--unset="], ["-uBAD=NAME"],
                    ["-u", "DROP", "--unset=BAD=NAME"]):
        check([*options, "--", "A=b", "/usr/bin/touch", marker], 125)
        assert not marker.exists(), options

check(["--unset=DROP", "-uKEEP"])
check(["-u", "DROP", "DROP=new", "/usr/bin/printenv", "DROP", "KEEP"])
check(["-u", "BAD=NAME", "-i", "A=b"])
check(["--unset=", "-", "A=b"])
check(["--", "-", "A=b"])
check(["--", "/usr/bin/printf", "%s\\n", "--unset=BAD=NAME", "-u", "-", "--"])
