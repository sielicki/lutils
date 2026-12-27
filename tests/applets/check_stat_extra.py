# SPDX-License-Identifier: Apache-2.0
"""Check stat's choice of link or target metadata and handling of broken links."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args, output, status=0):
    result = subprocess.run([sys.argv[1], "stat", *args], cwd=root,
                            capture_output=True, timeout=5)
    assert (result.returncode, result.stdout) == (status, output), result
    if status:
        assert b"dangling" in result.stderr, result
    else:
        assert not result.stderr, result


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    (root / "target").write_bytes(b"data")
    (root / "link").symlink_to("target")
    (root / "dangling").symlink_to("missing")
    (root / "-L").symlink_to("link")

    fmt = "%n %F %s"
    check("-c", fmt, "link", "dangling",
          output=b"link symbolic link 6\ndangling symbolic link 7\n")
    check("-L", "-c", fmt, "link", output=b"link regular file 4\n")
    check("-c", fmt, "--dereference", "--", "-L", output=b"-L regular file 4\n")
    check("-Lc", fmt, "dangling", "link", status=1, output=b"link regular file 4\n")
