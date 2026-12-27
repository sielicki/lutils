# SPDX-License-Identifier: Apache-2.0
"""Check w option diagnostics and repeated header flags."""
import subprocess
import sys


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=15)
    return result.returncode, result.stdout, result.stderr


applet = [sys.argv[1], "w"]
usage = b"Usage: w [-h|--no-header] [--]\n"
for args in [("--invalid-option",), ("-h", "--unknown"), ("-hZ",), ("--no-header=1",)]:
    # procps lists more options. Compare the diagnostic and check our own synopsis.
    status, output, errors = run("w", *args)
    assert status == 1 and not output and errors, (args, status, output, errors)
    actual = run(*applet, *args)
    assert actual == (status, output, errors.splitlines()[0] + b"\n\n" + usage), (args, actual)

assert run(*applet, "--", "-h") == (1, b"", b"w: unexpected operand '-h'\n\n" + usage)
assert run(*applet, "-h", "--help") == run(*applet, "--help")
header = b"UID TTY_NR SESSION PID WHAT"
for args in [("--",), ("-hh",), ("--no-header", "-h", "--")]:
    status, output, errors = run(*applet, *args)
    assert status == 0 and not errors, (args, status, errors)
    assert (header in output.splitlines()) == (args == ("--",)), (args, output)
