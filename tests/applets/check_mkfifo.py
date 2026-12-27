# SPDX-License-Identifier: Apache-2.0
"""Check FIFO permissions against GNU mkfifo under controlled creation masks."""

from pathlib import Path
import stat
import subprocess
import sys
import tempfile


def create(command, options, mask):
    with tempfile.TemporaryDirectory() as work:
        result = subprocess.run([*command, *options, "first", "second"], cwd=work,
                                umask=mask, capture_output=True, timeout=5)
        assert (result.returncode, result.stdout, result.stderr) == (0, b"", b""), result
        # Inspect the entries without opening either end of a pipe.
        modes = {path.name: path.lstat().st_mode for path in Path(work).iterdir()}
        assert modes.keys() == {"first", "second"} and all(map(stat.S_ISFIFO, modes.values())), modes
        return modes


for mask, options in [
    (0o077, []),
    (0o777, ["--mode=666"]),
    (0o077, ["-m", "u=rw,g=r"]),
    (0o077, ["-m", "+x"]),
    (0o022, ["-m", "-w"]),
    (0o027, ["--mode", "=rw"]),
    (0, ["-ma+X"]),
]:
    expected = create(["mkfifo"], options, mask)
    actual = create([sys.argv[1], "mkfifo"], options, mask)
    assert actual == expected, (mask, options, actual, expected)
