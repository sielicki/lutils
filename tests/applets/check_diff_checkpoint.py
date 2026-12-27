# SPDX-License-Identifier: Apache-2.0
"""Apply a recursive diff as the nixpkgs checkpoint builder would."""

from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    for name in ("old", "new"):
        folder = root / name / "nested"
        folder.mkdir(parents=True)
        (folder / "file").write_text("common\n" * 8 + name + "\n" + "after\n" * 8)
        (folder / "other").write_bytes(name.encode())
    patch = subprocess.run([sys.argv[1], "diff", "-ur", "old", "new"], cwd=root,
                           capture_output=True, timeout=10)
    assert patch.returncode == 1 and not patch.stderr and patch.stdout, patch
    subprocess.run(["patch", "--batch", "-p1"], cwd=root / "old", input=patch.stdout,
                   check=True, timeout=10)
    for name in ("file", "other"):
        assert (root / "old/nested" / name).read_bytes() == (root / "new/nested" / name).read_bytes()
