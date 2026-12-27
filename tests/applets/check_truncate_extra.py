# SPDX-License-Identifier: Apache-2.0
"""Check truncate's no-create option and its existing link restrictions."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args, status=0):
    result = subprocess.run(
        [sys.argv[1], "truncate", *args], cwd=work, capture_output=True, timeout=10,
    )
    assert result.returncode == status, result
    assert not result.stdout, result
    assert bool(result.stderr) == bool(status), result


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    existing = root / "existing"
    existing.write_bytes(b"abcd")
    run("-c", "-s", "2", "missing", "existing")
    assert not (root / "missing").exists()
    assert existing.read_bytes() == b"ab"

    run("-s", "4", "--no-create", "existing", "absent")
    assert existing.read_bytes() == b"ab\0\0"
    assert not (root / "absent").exists()

    for options in [
        ("--size=%0",), ("-s/0",), ("-s", "8EiB"), ("-s+1bad",),
        ("-r", "missing"), ("-r", "existing", "-s", "1"),
        ("-o", "--reference=existing"), ("-s+1", "--size=bad"),
    ]:
        run(*options, "absent", "existing", status=1)
        assert not (root / "absent").exists()
        assert existing.read_bytes() == b"ab\0\0"

    (root / "alias").symlink_to("existing")
    run("-c", "-s", "0", "alias", status=1)
    run("-os+1", "alias", status=1)
    assert existing.read_bytes() == b"ab\0\0"
    (root / "second").hardlink_to(existing)
    run("--no-create", "-s", "0", "second", status=1)
    run("--size=-1", "second", status=1)
    assert existing.read_bytes() == b"ab\0\0"
