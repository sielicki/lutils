# SPDX-License-Identifier: Apache-2.0
"""Check a stable two-child process tree without depending on services on the host."""

from pathlib import Path
import subprocess
import sys
import tempfile


parent_script = """
import subprocess, sys
with subprocess.Popen(["sleep", "45"]) as sleeper, \
     subprocess.Popen(["cat"], stdin=subprocess.PIPE) as reader:
    try:
        print(sleeper.pid, reader.pid, flush=True)
        sys.stdin.read(1)
    finally:
        sleeper.terminate()
        reader.terminate()
"""


def check(pid, flags, expected):
    p = subprocess.run([sys.argv[1], "pstree", *flags, str(pid)], timeout=10, capture_output=True)
    assert (p.returncode, p.stdout, p.stderr) == (0, expected.encode(), b""), p


with tempfile.TemporaryDirectory() as tmp:
    with subprocess.Popen([sys.executable, "-c", parent_script], cwd=tmp, text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as parent:
        try:
            sleep, cat = map(int, parent.stdout.readline().split())
            name = Path(f"/proc/{parent.pid}/comm").read_text().strip()
            check(cat, [], "cat\n")
            check(sleep, ["-p"], f"sleep({sleep})\n")
            check(parent.pid, [], f"{name}-+-cat\n{' ' * (len(name) + 1)}`-sleep\n")
            label = f"{name}({parent.pid})"
            check(parent.pid, ["-p"], f"{label}-+-cat({cat})\n{' ' * (len(label) + 1)}`-sleep({sleep})\n")
        finally:
            parent.stdin.close()
            parent.wait(timeout=5)
