# SPDX-License-Identifier: Apache-2.0
"""Do not overwrite paths selected by an untrusted header."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    work = root / "work"
    work.mkdir()
    outside = root / "outside"
    outside.write_bytes(b"untouched")
    (work / "link").symlink_to(outside)
    (work / "existing").write_bytes(b"keep")
    for name in ("../outside", str(outside), "link", "existing"):
        result = subprocess.run([sys.argv[1], "uudecode"], cwd=work, capture_output=True,
                                input=f"begin-base64 755 {name}\nQUJD\n====\n".encode(), timeout=10)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert outside.read_bytes() == b"untouched"
        assert (work / "existing").read_bytes() == b"keep"
        assert (work / "link").is_symlink()
    for body in ("QQ==Qg==", "QUI=\nQQ==", "QQ=A"):
        result = subprocess.run([sys.argv[1], "uudecode"], cwd=work, capture_output=True,
                                input=f"begin-base64 644 output\n{body}\n====\n".encode(), timeout=10)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert not (work / "output").exists()
