# SPDX-License-Identifier: Apache-2.0
"""Compare mkdir modes and untouched existing paths with GNU mkdir."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(command, args, mask):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "existing").mkdir()
        (root / "existing").chmod(0o711)
        (root / "alias").symlink_to("existing")
        result = subprocess.run([*command, *args], cwd=root, umask=mask,
                                capture_output=True, timeout=5)
        modes = {str(p.relative_to(root)): p.lstat().st_mode for p in root.rglob("*")}
        return result.returncode, result.stdout, result.stderr, modes


def check(*args, mask=0o077):
    expected = run(["mkdir"], args, mask)
    actual = run([sys.argv[1], "mkdir"], args, mask)
    assert actual == expected, (args, actual, expected)


check("-m", "700", "private", mask=0)
check("--mode=0750", "-p", "one/child///", "two/child", "existing", "alias")
check("-m770", "--", "-directory")
check("--mode", "700", "existing", "later")
check("before", "-p", "-m", "888", "after/child")
check("--mode=go-w", "public", mask=0o077)
check("-vp", "-m", "u=rwx,g=rx,o=", "sealed/child", "sealed/next", mask=0o377)
check("-m", "a=rwx,+t", "shared")

# Linux mkdir can silently ignore set-ID requests. Reject them before
# creating even the first parent of a verbose multi-operand invocation.
for mode in ("g+s", "u+s", "u=rwx,g-s"):
    status, out, err, modes = run([sys.argv[1], "mkdir"], ("-vp", "first/d", "-m", mode, "last"), 0)
    assert status == 1 and not out and b"invalid mode" in err, (mode, status, out, err)
    assert set(modes) == {"existing", "alias"}, (mode, modes)
