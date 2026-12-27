# SPDX-License-Identifier: Apache-2.0
"""Compare mkdir failures and subsequent directory creation with GNU mkdir."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(command, locale):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "existing").mkdir(mode=0o711)
        (root / "existing/file").write_bytes(b"keep")
        (root / "alias").symlink_to("existing/file")
        (root / "dangling").symlink_to("missing")
        result = subprocess.run(command, cwd=root, env={**os.environ, "LC_ALL": locale},
                                umask=0o027, capture_output=True, timeout=5)
        tree = {str(p.relative_to(root)): p.lstat().st_mode for p in root.rglob("*")}
        assert (root / "existing/file").read_bytes() == b"keep"
        return result.returncode, result.stdout, result.stderr, tree


for locale in ("C", "C.UTF-8"):
    for args in (
        ["existing", "later"],
        ["existing/file/child"],
        ["-p", "existing/file/child", "later/sub"],
        ["-p", "existing/file", "alias/child", "dangling/child"],
        ["--parents", "-m", "705", "existing//file/sub/child", "later/sub///", "existing"],
        ["-m", "888", "new"],
    ):
        expected = run(["mkdir", *args], locale)
        actual = run([sys.argv[1], "mkdir", *args], locale)
        assert actual == expected, (locale, args, actual, expected)
