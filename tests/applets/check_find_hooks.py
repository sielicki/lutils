# SPDX-License-Identifier: Apache-2.0
"""Exercise GNU find hook arguments on the same files for stable inode and time fields."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args, status=0, tz="UTC"):
    def run(*cmd):
        return subprocess.run([*cmd, *args], cwd=work, capture_output=True, timeout=5,
                              env={**os.environ, "PATH": "/usr/bin:/bin", "TZ": tz})

    expected = run("/usr/bin/find")
    actual = run(sys.argv[1], "find")
    assert expected.returncode == actual.returncode == status, (expected, actual)
    assert expected.stdout == actual.stdout, (expected, actual)
    assert bool(actual.stderr) == bool(expected.stderr), (expected, actual)


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    (root / "lib/debug").mkdir(parents=True)
    (root / "lib/debug/a").touch()
    tool = root / "lib/my tool"
    tool.touch(mode=0o755)
    os.link(tool, root / "lib/alias")
    (root / "lib/component.so.1").touch()
    stamp = 1_730_000_000_123_456_789
    os.utime(tool, ns=(stamp, stamp))

    check("lib", "-type", "f", "-a", "!", "-path", "lib/debug/*",
          "-printf", r"%D-%i,%p\0")
    check("lib", "-type", "f", "-not", "-newer", "lib/alias",
          "-printf", r'%T@ "%p"\0')
    check("lib", "-type", "f", "-perm", "-0100", "-print0")
    check("lib", "-executable", "-type", "f", "-perm", "/0111", "-print")
    check("lib", "-execdir", "printf", "%s\\n", "{}", ";")
    check("lib", "-type", "f", "-regextype", "posix-extended", "-regex",
          r".*\.(so|a)(\.[0-9]+)?", "-printf", r"%f:%m:%d\n")
    check("lib", "-exec", "false", "{}", ";", "-print")
    check("lib", "-exec", "true", "{}", status=1)
    check("lib/alias", "lib/debug/a", "-execdir", "printf", "%s", "{}", "+", "-quit")
    check("missing", "lib/alias", "-quit", status=1)
    check("lib", "-newermt", "2025-02-29", status=1)
    check("lib/alias", "-newermt", "2024-10-27 00:00:00", tz="EST5")
    check("lib/alias", "-newermt", "2024-10-27 00:00:00 UTC", tz="EST5")
    check("lib", "-samefile", "missing", status=1)
    check("lib", "-fprint", "missing/list", status=1)
    check("lib", "-files0-from", "lib/alias", status=1)
    check("lib", "-exec", "touch", "ran", ";", "-unknown", status=1)
    assert not (root / "ran").exists()

    # Reject invalid expressions before opening a requested destination.
    saved = root / "saved"
    saved.write_bytes(b"keep")
    for args in (("-fprint", "saved", "-unknown"),
                 ("-fprintf", "saved", "%"),
                 ("-fprint0", "saved", "-files0-from", "lib/alias")):
        result = subprocess.run([sys.argv[1], "find", "lib", *args], cwd=work,
                                capture_output=True, timeout=5)
        assert result.returncode == 1 and result.stderr and not result.stdout, result
        assert saved.read_bytes() == b"keep"

    # Meteor and Softmaker list broken links before executing their cleanup.
    (root / "lib/broken link").symlink_to("target with\ttab")
    check("lib", "-xtype", "l", "-ls", "-exec", "printf", "<%s>\\n", "{}", ";")
    check("lib", "-type", "f", "-ls")
    check("-L", "lib/alias", "-ls")
