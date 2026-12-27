# SPDX-License-Identifier: Apache-2.0
"""Check actual xargs overlap and that failed runs reap every launched worker."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(work, options, data, script):
    return subprocess.run(
        [sys.argv[1], "xargs", *options, sys.executable, "-c", script],
        input=data, cwd=work, capture_output=True, timeout=10,
    )


# A worker waiting for item three must not block the next job after item
# two exits. Verify a two-job limit without comparing wall-clock durations.
worker = """
import fcntl
from pathlib import Path
import sys
import time

def record(delta):
    with open("count", "r+") as count:
        fcntl.flock(count, fcntl.LOCK_EX)
        n = int(count.read()) + delta
        count.seek(0)
        count.write(str(n))
        count.truncate()
        assert 0 <= n <= 2, n

record(1)
item = sys.argv[1]
Path(item).touch()
if item == "one":
    while not Path("three").exists():
        time.sleep(0.01)
record(-1)
"""

with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    (root / "count").write_text("0")
    result = run(work, ["-P2", "-n1"], b"one two three four", worker)
    assert result.returncode == 0, result
    assert (root / "count").read_text() == "0"
    assert {p.name for p in root.iterdir()} == {"count", "one", "two", "three", "four"}

with tempfile.TemporaryDirectory() as work:
    result = run(work, ["-P", "2", "-n1"], b"one two three", """
import sys
from pathlib import Path
import time
if sys.argv[1] == 'one':
    while not Path('two').exists():
        time.sleep(0.01)
    sys.exit(255)
Path(sys.argv[1]).touch()
time.sleep(0.5)
Path('finished').touch()
""")
    assert result.returncode == 124, result
    assert {p.name for p in Path(work).iterdir()} == {"two", "finished"}

with tempfile.TemporaryDirectory() as work:
    result = run(work, ["-P-1", "-n1"], b"one", "open('ran', 'w').close()")
    assert result.returncode and result.stderr and not list(Path(work).iterdir()), result
