# SPDX-License-Identifier: Apache-2.0
"""Keep recursive rm inside the intended directory, even with -f."""

from pathlib import Path
import select
import subprocess
import sys
import tempfile


rm = [sys.argv[1], "rm"]


def run(command, *args, status=1):
    result = subprocess.run([*command, *args], cwd=work, input=b"",
                            capture_output=True, timeout=5)
    assert result.returncode == status, (args, result)
    assert not result.stdout and bool(result.stderr) == bool(status), result


with tempfile.TemporaryDirectory() as work:
    tree = Path(work, "tree")
    (tree / "child").mkdir(parents=True)
    data = tree / "keep"
    data.write_bytes(b"stay")
    alias = Path(work, "alias")
    alias.symlink_to("tree")

    for command in (["/bin/rm"], rm):
        for operand in ("tree/.", "tree/.///", "tree/child/..", "tree/child/..//"):
            run(command, "-rf", operand)
            assert data.read_bytes() == b"stay" and (tree / "child").is_dir()

    for operand in ("alias/", "alias///", "tree/keep/"):
        run(rm, "-rf", operand)
        assert alias.is_symlink() and data.read_bytes() == b"stay"
    # Invalid flags following operands must still abort before any removal.
    run(rm, "-rf", "tree", "--one-file-system", "--invalid-option")
    assert data.read_bytes() == b"stay"
    for option in ("--one-file-system", "--preserve-root=all"):
        run(rm, "-rf", "tree/child/..", option)
        run(rm, "-rf", "alias///", option)
        assert alias.is_symlink() and data.read_bytes() == b"stay"

    # Replace a directory with a symlink while rm waits for consent.
    pending = Path(work, "pending")
    pending.mkdir()
    with subprocess.Popen([*rm, "-ri", "pending"], cwd=work, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        try:
            assert select.select([proc.stderr], [], [], 5)[0]
            pending.rename(Path(work, "original"))
            pending.symlink_to("tree")
            out, err = proc.communicate(b"y\n" * 10, timeout=5)
            assert proc.returncode == 1 and not out and b"Not a directory" in err, err
            assert pending.is_symlink() and data.read_bytes() == b"stay"
        finally:
            if proc.poll() is None:
                proc.kill()

    run(rm, "-rf", "alias", status=0)
    assert not alias.is_symlink() and data.read_bytes() == b"stay"
    run(rm, "-rf", "tree///", status=0)
    assert not tree.exists()
