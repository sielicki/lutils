# SPDX-License-Identifier: Apache-2.0
"""Check shred's long options and file safeguards in a temporary directory."""

from pathlib import Path
import subprocess
import sys
import tempfile


def shred(*args, status=0):
    result = subprocess.run([sys.argv[1], "shred", *args], cwd=root,
                            capture_output=True, timeout=5)
    assert result.returncode == status, (args, result)
    assert not result.stdout
    assert bool(result.stderr) == (status != 0), result


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    target = root / "input"
    original = b"x" * 65537
    target.write_bytes(original)

    shred("--iterations=0", "input")
    assert target.read_bytes() == original
    shred("--zero", "--iterations", "0", "--exact", "input")
    assert target.read_bytes() == bytes(len(original))

    target.write_bytes(original)
    for count in ("", "-1", "bad"):
        shred(f"--iterations={count}", "--zero", "input", status=1)
        assert target.read_bytes() == original

    (root / "alias").symlink_to("input")
    shred("--iterations=0", "--zero", "alias", status=1)
    assert target.read_bytes() == original
    (root / "second").hardlink_to(target)
    shred("--iterations=0", "--zero", "input", status=1)
    assert target.read_bytes() == original
