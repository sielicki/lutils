# SPDX-License-Identifier: Apache-2.0
"""Use a clock boundary between writes to make the activity marker observable."""

import select
import subprocess
import sys
import time


with subprocess.Popen([sys.argv[1], "pipe_progress"], stdin=subprocess.PIPE,
                      stdout=subprocess.PIPE, stderr=subprocess.PIPE) as stream:
    data = b"start\xff\x00"
    stream.stdin.write(data)
    stream.stdin.flush()
    if not select.select([stream.stdout], [], [], 5)[0]:
        stream.kill()
        raise AssertionError("waiting for a full buffer while the writer is live")
    assert stream.stdout.read(len(data)) == data
    time.sleep(1.05)
    more = bytes(range(256)) * 257
    out, err = stream.communicate(more, timeout=10)
    assert stream.returncode == 0 and out == more
    assert err.endswith(b"\n") and err[:-1] and set(err[:-1]) == {ord(".")}, err
