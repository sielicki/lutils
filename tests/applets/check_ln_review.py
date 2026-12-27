# SPDX-License-Identifier: Apache-2.0
"""Compare exact and directory destinations with GNU ln on disposable files."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(command):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = root / "source"
        source.write_bytes(b"keep")
        directory = root / "directory"
        directory.mkdir()
        alias = root / "alias"
        alias.symlink_to("directory")

        def ln(*args, status=0, error=None):
            result = subprocess.run([*command, *args], cwd=root,
                                    capture_output=True, timeout=5)
            assert result.returncode == status, (args, result)
            assert not result.stdout, (args, result)
            if error:
                assert error in result.stderr, (args, result)
            elif status:
                assert result.stderr, (args, result)
            else:
                assert not result.stderr, (args, result)

        ln("--no-target-directory", "source", "hard")
        assert not (root / "hard").is_symlink() and (root / "hard").samefile(source)
        ln("-sT", "../missing", "dangling")
        assert os.readlink(root / "dangling") == "../missing"

        ln("--no-target-directory", "source", "directory", status=1)
        ln("-T", "source", "alias", status=1, error=b"File exists")
        ln("-Ts", "other", "alias", status=1, error=b"File exists")
        ln("-s", "--no-target-directory", "other", "dangling", status=1, error=b"File exists")
        assert os.readlink(alias) == "directory" and not list(directory.iterdir())
        assert os.readlink(root / "dangling") == "../missing"

        ln("-sT", "dir/missing", status=1)
        assert not os.path.lexists(root / "missing")
        ln("-s", "--", "-T", "alias")
        assert os.readlink(directory / "-T") == "-T"


check(["ln"])
check([sys.argv[1], "ln"])
