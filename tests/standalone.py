"""Check that each registered command has its own unprivileged entry point."""

import os
from pathlib import Path
import stat
import subprocess
import tempfile

from corpus import tracked_utilities


directory = Path("bazel-bin/bin").resolve()
commands = tracked_utilities()
inodes = set()
for name in sorted(commands):
    path = directory / name
    info = path.lstat()
    assert stat.S_ISREG(info.st_mode) and os.access(path, os.X_OK), name
    assert not info.st_mode & (stat.S_ISUID | stat.S_ISGID), name
    assert (info.st_dev, info.st_ino) not in inodes, name
    inodes.add((info.st_dev, info.st_ino))

# Neither argv[0] nor an applet name in argv[1] may redirect the entry point.
with tempfile.TemporaryDirectory() as tmp:
    alias = Path(tmp) / "true"
    alias.symlink_to(directory / "false")
    assert subprocess.run([alias, "true"], timeout=10).returncode == 1
    assert subprocess.run([directory / "true", "false"], timeout=10).returncode == 0
    assert subprocess.run([directory / "[", "foo", "]"], timeout=10).returncode == 0

print(f"Verified {len(commands)} independent executables")
