# SPDX-License-Identifier: Apache-2.0
"""Check that each registered command has its own unprivileged entry point."""

import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile

from corpus import implemented_utilities


directory = Path("bazel-bin/bin").resolve()
commands = implemented_utilities()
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

# Trace both linked libraries and dlopen on -P. In the C locale a
# non-UTF-8 prefix must still count towards the byte offset.
darwin = sys.platform == "darwin"
trace = {"DYLD_PRINT_LIBRARIES": "1"} if darwin else {"LD_DEBUG": "libs"}
probe = subprocess.run(
    [directory / "grep", "-Pbo", r"(?<=id=)([a-z]+):\1\b"],
    input=b"\xffid=abc:abc\nid=abc:xyz\n", capture_output=True, timeout=10,
    env={**os.environ, "LC_ALL": "C", **trace},
)
assert (probe.returncode, probe.stdout) == (0, b"4:abc:abc\n"), probe
assert (b"libSystem" if darwin else b"libc.so") in probe.stderr, "expected a loader trace"
assert b"libpcre" not in probe.stderr, probe.stderr
print("Verified grep -P byte offsets without loading libpcre")

print(f"Verified {len(commands)} independent executables")
