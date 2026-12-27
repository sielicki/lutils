# SPDX-License-Identifier: Apache-2.0
"""Check visible descriptors with the parent process as a stable fixture."""

import os
import subprocess
import sys
import tempfile


def listing(*args):
    with subprocess.Popen([sys.argv[1], "lsof", *args],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
        try:
            data, err = process.communicate(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            raise
        assert process.returncode == 0 and err == b"", (process.returncode, err)
        records = data.splitlines()
        assert not any(row.startswith(f"{process.pid}\t".encode()) for row in records)
        return records


with tempfile.TemporaryDirectory() as work:
    path = os.path.join(os.fsencode(work), b"open \xff file")
    pid = str(os.getpid())
    exe = os.readlink(b"/proc/self/exe")
    with open(path, "xb") as stream:
        record = b"\t".join([pid.encode(), exe, str(stream.fileno()).encode(), path])
        assert record in listing()
        selected = listing("-p", pid)
        assert record in selected and all(row.startswith(pid.encode() + b"\t") for row in selected)
        os.unlink(path)
        assert record + b" (deleted)" in listing("-p", pid)
    assert record + b" (deleted)" not in listing("-p", pid)
