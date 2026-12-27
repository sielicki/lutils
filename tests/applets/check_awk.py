# SPDX-License-Identifier: Apache-2.0
"""Check parsing before input and record output from live pipes."""
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile


for args in (["{printNR}"], ["{print $-1}"], ["{print $1,}"], ["{print $2"], ["{print $1} {print}"],
             ["-F", "::", "{print}"], ["{print $0 > file}"], ["{system(\"date\")}"]):
    with tempfile.TemporaryFile() as records:
        records.write(b"one two\n")
        records.seek(0)
        result = subprocess.run([sys.argv[1], "awk", *args], stdin=records,
                                capture_output=True, timeout=5)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert records.tell() == 0, args


def first_record(stream, writer, width):
    # Send a record spanning multiple reads and keep the writer open.
    writer.write(b"x" * width + b" \xff\n")
    writer.flush()
    if not select.select([stream.stdout], [], [], 5)[0]:
        stream.kill()
        raise AssertionError(f"awk waited for EOF before printing a record: {stream.args}")
    return stream.stdout.read1(64)


cmd = [sys.argv[1], "awk", "{print $2}"]
for files in ([], ["/dev/stdin"]):
    with subprocess.Popen([*cmd, *files], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as stream:
        first = first_record(stream, stream.stdin, 5000)
        out, err = stream.communicate(b"a b", timeout=5)
        assert (stream.returncode, first, out, err) == (0, b"\xff\n", b"b\n", b"")


with tempfile.TemporaryDirectory() as root:
    fifo = Path(root, "events")
    os.mkfifo(fifo)
    # A temporary reader lets the writer open without waiting for the child.
    reader = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
    try:
        with fifo.open("wb") as writer, subprocess.Popen(
                [*cmd, fifo], stdout=subprocess.PIPE, stderr=subprocess.PIPE) as stream:
            first = first_record(stream, writer, 8)
            writer.close()
            out, err = stream.communicate(timeout=5)
            assert (stream.returncode, first, out, err) == (0, b"\xff\n", b"", b"")
    finally:
        os.close(reader)
