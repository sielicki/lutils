# SPDX-License-Identifier: Apache-2.0
from pathlib import Path
import subprocess
import sys
import tempfile


command = [sys.argv[1], "uncompress"]
for bad in (b"", b"not .Z", b"\x1f\x9d\x90\x41", b"\x1f\x9d\x98", b"\x1f\x9d\x90\xff\x01"):
    result = subprocess.run(command, input=bad, capture_output=True, timeout=5)
    assert result.returncode and result.stderr and not result.stdout, result

with tempfile.TemporaryDirectory() as work:
    path = Path(work, "sample.Z")
    # Nine-bit literal, followed by two codes referring to previous output.
    data = b"\x1f\x9d\x90" + (65 | 257 << 9 | 258 << 18).to_bytes(4, "little")
    path.write_bytes(data)
    for tool in (["gzip", "-dc"], [*command, "-c"]):
        result = subprocess.run([*tool, path], capture_output=True, timeout=5)
        assert (result.returncode, result.stdout, result.stderr) == (0, b"AAAAAA", b""), result
    result = subprocess.run([*command, path], capture_output=True, timeout=5)
    assert result.returncode and result.stderr and not result.stdout, result
    assert list(Path(work).iterdir()) == [path] and path.read_bytes() == data
