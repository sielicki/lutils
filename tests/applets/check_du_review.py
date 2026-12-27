# SPDX-License-Identifier: Apache-2.0
"""Compare allocated and apparent sizes with GNU du on the same files."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args):
    def run(*command):
        return subprocess.run(
            [*command, *args], cwd=work, env=env, capture_output=True, timeout=5
        )

    expected = run("du")
    actual = run(sys.argv[1], "du")
    assert expected.returncode == actual.returncode == 0, (expected, actual)
    assert expected.stdout == actual.stdout, (expected, actual)
    assert expected.stderr == actual.stderr == b"", (expected, actual)


env = os.environ.copy()
for key in ("DU_BLOCK_SIZE", "BLOCK_SIZE", "BLOCKSIZE", "POSIXLY_CORRECT"):
    env.pop(key, None)

with tempfile.TemporaryDirectory() as work:
    tree = Path(work) / "tree"
    tree.mkdir()
    (tree / "tiny").write_bytes(b"data")
    with (tree / "sparse").open("wb") as sparse:
        sparse.truncate(1024 * 1024 + 1)
    (tree / "link").symlink_to("tiny")

    check("-s", "tree/tiny")
    check("tree/sparse", "tree/link")
    check("-s", "tree")
    check("-s", "--apparent-size", "tree")
    check("-sb", "tree")
    check("-b", "tree/sparse")
