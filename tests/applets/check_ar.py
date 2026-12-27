# SPDX-License-Identifier: Apache-2.0
from pathlib import Path
import subprocess
import sys
import tempfile


sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from command_cases.ar import LONG_ARCHIVE, LONG_NAME


with tempfile.TemporaryDirectory() as work:
    path = Path(work, "archive.a")
    path.write_bytes(LONG_ARCHIVE)
    for args in (["t", path], ["p", path], ["p", path, LONG_NAME]):
        expected = subprocess.check_output(["ar", *args], timeout=10)
        result = subprocess.run([sys.argv[1], "ar", *args], capture_output=True, timeout=10)
        assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result
    path.write_bytes(path.read_bytes()[:-3])
    bad = subprocess.run([sys.argv[1], "ar", "t", path], capture_output=True, timeout=10)
    assert bad.returncode and bad.stderr
