# SPDX-License-Identifier: Apache-2.0
"""Output collisions must preserve existing files, including symlink targets."""

from pathlib import Path
import subprocess
import sys
import tempfile


binary = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    (root / "keep").write_bytes(b"untouched")
    (root / "part-01.bin").symlink_to("keep")
    for mode in ("-b1", "-C1", "-n2", "-nl/2", "-nr/2"):
        result = subprocess.run(
            [binary, "split", mode, "-d", "--additional-suffix=.bin", "-", "part-"],
            input=b"a\nb\n", capture_output=True, cwd=root, timeout=10,
        )
        assert result.returncode == 1, (mode, result)
        assert (root / "part-01.bin").is_symlink()
        assert (root / "keep").read_bytes() == b"untouched"
        (root / "part-00.bin").unlink()
