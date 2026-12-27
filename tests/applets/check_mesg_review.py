# SPDX-License-Identifier: Apache-2.0
"""Compare mesg with util-linux on redirected streams and private terminals."""
import os
import pty
import stat
import subprocess
import sys


def run(command, *args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE):
    result = subprocess.run(
        [*command, *args], stdin=stdin, stdout=stdout, stderr=subprocess.PIPE,
        env={**os.environ, "LC_ALL": "C"}, timeout=5,
    )
    return result.returncode, result.stdout, result.stderr


reference = ["mesg"]
candidate = [sys.argv[1], "mesg"]
for args in [(), ("-v",), ("y",), ("--verbose", "--", "n")]:
    expected = run(reference, *args)
    actual = run(candidate, *args)
    assert actual == expected, (args, actual, expected)


master, slave = pty.openpty()
try:
    # Other-write alone also allows messages. Only stdin is a terminal.
    os.fchmod(slave, 0o602)
    expected = run(reference, stdin=slave)
    actual = run(candidate, stdin=slave)
    assert actual == expected == (0, b"is y\n", b""), (actual, expected)

    # With stdin redirected, the setter must use the terminal on stdout.
    for command in [reference, candidate]:
        os.fchmod(slave, 0o620)
        result = run(command, "n", stdout=slave)
        assert result == (1, None, b""), (command, result)
        assert stat.S_IMODE(os.fstat(slave).st_mode) == 0o600, command
finally:
    os.close(slave)
    os.close(master)
