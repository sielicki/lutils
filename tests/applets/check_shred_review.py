# SPDX-License-Identifier: Apache-2.0
"""Exercise descriptor-based overwrites on disposable files only."""

from pathlib import Path
import resource
import signal
import subprocess
import sys
import tempfile


def limit_writes():
    # Force a short write followed by EFBIG in the child only.
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (17, 17))


with tempfile.TemporaryDirectory() as tmp:
    target = Path(tmp, "input")
    original = b"x" * 65537
    target.write_bytes(original)
    inode = target.stat().st_ino
    cmd = [sys.argv[1], "shred", "-n", "0", "-x", "-z", target]

    # A write-only file needs neither read access nor truncation.
    target.chmod(0o200)
    result = subprocess.run(cmd, capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (0, b"", b""), result
    target.chmod(0o600)
    assert target.stat().st_ino == inode
    assert target.read_bytes() == bytes(len(original))

    target.write_bytes(original)
    result = subprocess.run(cmd, capture_output=True, timeout=5, preexec_fn=limit_writes)
    assert result.returncode == 1 and not result.stdout, result
    assert result.stderr.startswith(b"shred: "), result
    assert target.read_bytes() == bytes(17) + original[17:]

    # During rounding, the first short write grows the file. Retrying should
    # reach the child's size limit, without reporting a concurrent change.
    target.write_bytes(b"abcd")
    result = subprocess.run([sys.argv[1], "shred", "-n", "0", "-z", target],
                            capture_output=True, timeout=5, preexec_fn=limit_writes)
    assert result.returncode == 1 and not result.stdout, result
    assert b"File too large" in result.stderr, result
    assert target.read_bytes() == bytes(17)
