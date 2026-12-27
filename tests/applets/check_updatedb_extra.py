# SPDX-License-Identifier: Apache-2.0
"""Check updatedb option order and private, exclusive database creation."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args, status=0):
    result = subprocess.run(
        [sys.argv[1], "updatedb", *args], cwd=work, capture_output=True, timeout=10
    )
    assert result.returncode == status, (args, result)
    assert result.stdout == b"", result
    assert bool(result.stderr) == (status != 0), result


with tempfile.TemporaryDirectory() as work:
    root = Path(work) / "tree=a"
    root.mkdir()
    entry = root / "item"
    entry.touch()
    expected = os.fsencode(root.resolve()) + b"\0" + os.fsencode(entry.resolve()) + b"\0"
    db = Path(work) / "paths=b.db"

    for options in (
        ("--output=paths=b.db", "--database-root=tree=a"),
        ("--database-root=tree=a", "-o", db.name),
        ("-U", root.name, "--output=paths=b.db"),
        ("--output", db.name, "--database-root", root.name),
    ):
        run(*options)
        assert db.read_bytes() == expected
        assert db.stat().st_mode & 0o777 == 0o600
        db.unlink()

    db.write_bytes(b"keep")
    run("--output=paths=b.db", "--database-root=tree=a", status=1)
    assert db.read_bytes() == b"keep"
    db.unlink()

    for options in (
        ("--output=paths=b.db", "--database-root="),
        ("--output=paths=b.db", "-U", root.name, "--database-root=tree=a"),
        ("-U", root.name, "-o", db.name, "extra"),
    ):
        run(*options, status=1)
        assert not db.exists()
