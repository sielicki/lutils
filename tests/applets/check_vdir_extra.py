# SPDX-License-Identifier: Apache-2.0
"""Check vdir's hidden-entry filtering and detailed output."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


binary = Path(sys.argv[1]).resolve()


with tempfile.TemporaryDirectory() as work:
    root = Path(work)

    def run(*args):
        result = subprocess.run(
            [binary, "vdir", *args], cwd=root, capture_output=True, timeout=10,
        )
        assert result.returncode == 0 and not result.stderr, (args, result)
        return result.stdout

    def detail(name):
        stat = (root / name).lstat()
        return f"{stat.st_nlink}\t{stat.st_size}\t{stat.st_mtime_ns // 10**9}\t{name}\n".encode()

    (root / "visible").write_bytes(b"x")
    (root / ".hidden").write_bytes(b"data")
    (root / "..link").symlink_to("absent")
    for entry in root.iterdir():
        os.utime(entry, (1600000000, 1600000000), follow_symlinks=False)
    assert run() == detail("visible")
    expected = detail("..link") + detail(".hidden") + detail("visible")
    assert run("-A") == expected
    assert run("--almost-all", ".") == expected
    # Explicit long format includes permissions, owners, a total and link targets.
    assert run("-lA") == subprocess.check_output(["/usr/bin/vdir", "-lA"], cwd=root, timeout=10)
    assert run("-1A") == b"..link\n.hidden\nvisible\n"
    (root / "-A").touch()
    assert run("--", "-A") == detail("-A")
