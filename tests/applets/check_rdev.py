# SPDX-License-Identifier: Apache-2.0
"""Validate the root device against the mounted filesystem's device ID."""

import os
import stat
import subprocess
import sys


p = subprocess.run([sys.argv[1], "rdev"], capture_output=True, timeout=5)
assert not p.stderr, p
if p.returncode == 0:
    assert p.stdout.startswith(b"/dev/") and p.stdout.endswith(b" /\n"), p
    node = os.lstat(p.stdout[:-3])
    assert stat.S_ISBLK(node.st_mode) and node.st_rdev == os.stat("/").st_dev, p
else:
    assert p.returncode == 1 and not p.stdout, p
    # Containers often mount a virtual root without any matching block node.
    dev = os.stat("/").st_dev
    for entry in os.scandir("/dev"):
        mode = entry.stat(follow_symlinks=False)
        assert not stat.S_ISBLK(mode.st_mode) or mode.st_rdev != dev, entry.name
