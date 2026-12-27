# SPDX-License-Identifier: Apache-2.0
"""Process names in w must not inject terminal controls into the WHAT column."""
import fcntl
import os
import subprocess
import sys
import tempfile
import termios


def claim_terminal():
    os.setsid()
    fcntl.ioctl(0, termios.TIOCSCTTY, 0)


with tempfile.TemporaryDirectory() as directory:
    # Linux uses the executable basename for comm. Keep it within the 15-byte limit.
    name = "a\x1b[0m\r\t\x7f\u009bé".encode()
    alias = os.path.join(os.fsencode(directory), name)
    # Executing a driver first would replace the alias when it execs w.
    command = [sys.argv[1], "w", "-h"]
    if os.path.basename(sys.argv[1]) == "driver":
        command = [os.path.join(os.path.dirname(sys.argv[1]), "bin", "w"), "-h"]
    os.symlink(command[0], alias)
    master, slave = os.openpty()
    try:
        with subprocess.Popen(
            command, executable=alias,
            stdin=slave, preexec_fn=claim_terminal,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        ) as child:
            output, errors = child.communicate(timeout=15)
            assert child.returncode == 0 and not errors, (child.returncode, errors)
            pid = str(child.pid).encode()
            expected = [pid, pid, "a?[0m????é".encode()]
            assert any(line.split(maxsplit=4)[2:] == expected
                       for line in output.split(b"\n")), output
    finally:
        os.close(slave)
        os.close(master)
