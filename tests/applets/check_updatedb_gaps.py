# SPDX-License-Identifier: Apache-2.0
"""Check attached -U and -o paths in private updatedb indexes."""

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
    assert result.stdout == b"" and bool(result.stderr) == bool(status), result


with tempfile.TemporaryDirectory() as work:
    root = Path(work) / "-local tree"
    root.mkdir()
    entry = root / "item"
    entry.touch()
    expected = os.fsencode(root.resolve()) + b"\0" + os.fsencode(entry.resolve()) + b"\0"
    # A leading '=' belongs to the path when attached to a short option.
    db = Path(work) / "=paths.db"
    for options in (
        (f"-U{root.name}", f"-o{db.name}"),
        (f"-o{db.name}", "--database-root", root.name),
        ("--output", db.name, f"-U{root.name}"),
    ):
        run(*options)
        assert db.read_bytes() == expected
        assert db.stat().st_mode & 0o777 == 0o600
        db.unlink()

    run(f"-U{root.name}", f"-o{db.name}", "-oextra", status=1)
    assert not db.exists() and not (Path(work) / "extra").exists()

    db.write_bytes(b"keep")
    run(f"-o{db.name}", f"-U{root.name}", status=1)
    assert db.read_bytes() == b"keep"
