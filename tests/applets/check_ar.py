# SPDX-License-Identifier: Apache-2.0
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    path = Path(work, "archive.a")
    names = ["first", "a-long-member-name-with spaces", "last"]
    for i, name in enumerate(names):
        Path(work, name).write_bytes(bytes(range(i + 1)) + b"\xff")
    subprocess.run(["ar", "rc", path, *names], cwd=work, check=True, timeout=10)
    for args in (["t", path], ["p", path], ["p", path, names[1]]):
        expected = subprocess.check_output(["ar", *args], timeout=10)
        result = subprocess.run([sys.argv[1], "ar", *args], capture_output=True, timeout=10)
        assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result
    path.write_bytes(path.read_bytes()[:-3])
    bad = subprocess.run([sys.argv[1], "ar", "t", path], capture_output=True, timeout=10)
    assert bad.returncode and bad.stderr
