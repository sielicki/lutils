# SPDX-License-Identifier: Apache-2.0
"""Pass target arguments literally and reject invalid specifications up front."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    spec = Path(tmp, "Mimfile")
    command = [sys.argv[1], "mim"]
    spec.write_text('show|alias:\n\tprintf "%s" "$1"\n')
    for options in (["-f"], ["-c", "printf wrong > marker"]):
        result = subprocess.run([*command, *options], cwd=tmp, capture_output=True, timeout=5)
        assert result.returncode and result.stderr and not result.stdout, result
    literal = "$(printf wrong > marker)"
    result = subprocess.run([*command, "alias", literal], cwd=tmp, capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (0, literal.encode(), b""), result
    result = subprocess.run([*command, literal], cwd=tmp, capture_output=True, timeout=5)
    assert result.returncode == 1 and literal.encode() in result.stdout, result
    for content in (b"printf wrong > marker\n", b"bad name:\n\tprintf wrong > marker\n",
                    b"ok:\n\tprintf wrong > marker\nbad|:\n",
                    b"ok:\n\tprintf wrong > marker\n\xff\n",
                    b"ok:\n\tprintf wrong > marker\x00\n"):
        spec.write_bytes(content)
        result = subprocess.run(command, cwd=tmp, capture_output=True, timeout=5)
        assert result.returncode and result.stderr and not result.stdout, result
    assert list(Path(tmp).iterdir()) == [spec]
