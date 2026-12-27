# SPDX-License-Identifier: Apache-2.0
"""Check exclusive output creation and hexadecimal starts with letter digits."""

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

    data = b"a" * 1024 + b"b" * 1024 + b"cd"
    result = subprocess.run(
        [binary, "split", "--hex-suffixes=e", "-b1K", "--suffix-length=3"],
        input=data, capture_output=True, cwd=root, check=True, timeout=10,
    )
    assert not result.stdout and not result.stderr
    assert {p.name: p.read_bytes() for p in root.glob("x*")} == {
        "x00e": data[:1024], "x00f": data[1024:2048], "x010": data[2048:],
    }
