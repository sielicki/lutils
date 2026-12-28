# SPDX-License-Identifier: Apache-2.0
"""Compare tee's handling of failed writes and flushes with GNU tee."""

import os
from pathlib import Path
import select
import signal
import subprocess
import sys
import tempfile


def run(command, data, fail_stdout):
    with tempfile.TemporaryDirectory() as work, open("/dev/full", "wb") as full:
        files = ["before", "after"]
        if not fail_stdout:
            files.insert(1, "/dev/full")
        result = subprocess.run(
            [*command, *files], cwd=work, input=data, timeout=5,
            stdout=full if fail_stdout else subprocess.PIPE, stderr=subprocess.PIPE,
        )
        assert result.returncode == 1, (command, result.returncode, result.stderr)
        if not fail_stdout:
            assert result.stdout == data, command
        for name in ("before", "after"):
            assert Path(work, name).read_bytes() == data, (command, name)
        return result.stderr


for payload in (b"small\x00write", bytes(range(256)) * 129 + b"tail"):
    for redirect in (False, True):
        expected = run(["tee"], payload, redirect)
        actual = run([sys.argv[1], "tee"], payload, redirect)
        assert actual == expected, (len(payload), redirect, actual, expected)


def write_error(command, args, data, broken_pipe):
    with tempfile.TemporaryDirectory() as work:
        if broken_pipe:
            # No process holds a read end when tee begins writing.
            reader, writer = os.pipe()
            os.close(reader)
            with os.fdopen(writer, "wb") as pipe:
                result = subprocess.run(
                    [*command, *args, "after"], cwd=work, input=data, timeout=5,
                    stdout=pipe, stderr=subprocess.PIPE,
                )
        else:
            result = subprocess.run(
                [*command, *args, "/dev/full", "after"], cwd=work, input=data,
                timeout=5, capture_output=True,
            )
        return result.returncode, result.stdout, result.stderr, Path(work, "after").read_bytes()


for flags in (("-p",), ("--output-error",), ("--output-error=warn",),
              ("--output-error=warn-nopipe",), ("--output-error=exit",),
              ("--output-error=exit-nopipe",), ("--output-error=exit", "-p"),
              ("-p", "--output-error=exit")):
    for pipe in (False, True):
        # Use one small write for /dev/full. On an early exit the first
        # read length may otherwise depend on the platform's pipe capacity.
        data = bytes(range(256)) * 129 if pipe else b"small\x00write"
        expected = write_error(["tee"], flags, data, pipe)
        actual = write_error([sys.argv[1], "tee"], flags, data, pipe)
        assert actual == expected, (flags, pipe, actual[:3], expected[:3])


def interrupt(command, flag, signals):
    with tempfile.TemporaryDirectory() as work:
        with subprocess.Popen([*command, flag, "dst"], cwd=work, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
            # Receiving a whole chunk confirms startup and progress before EOF.
            first = b"x" * 8192
            proc.stdin.write(first)
            proc.stdin.flush()
            assert select.select([proc.stdout], [], [], 5)[0], command
            assert proc.stdout.read(len(first)) == first, command
            for _ in range(signals):
                proc.send_signal(signal.SIGINT)
            out, err = proc.communicate(b"tail", timeout=5)
            copied = Path(work, "dst").read_bytes()
            assert copied.startswith(first), (command, flag, len(copied), proc.returncode, err)
            return proc.returncode, out, err, copied[len(first):]


for flag in ("-i", "--ignore-interrupts"):
    # Exercise a single signal and a burst immediately before EOF. Check the
    # exit status too, as the process can fail after writing the final bytes.
    for signals in (1, 16):
        expected = interrupt(["tee"], flag, signals)
        actual = interrupt([sys.argv[1], "tee"], flag, signals)
        assert actual == expected == (0, b"tail", b"", b"tail"), (flag, signals, actual, expected)
