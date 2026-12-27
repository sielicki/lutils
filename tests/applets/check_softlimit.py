# SPDX-License-Identifier: Apache-2.0
"""Check actual caps, the hard ceiling and the parent's unchanged limits."""

from pathlib import Path
import resource
import subprocess
import sys
import tempfile


command = [sys.argv[1], "softlimit"]
before = resource.getrlimit(resource.RLIMIT_NOFILE)
with tempfile.TemporaryDirectory() as work:
    probe = ("import os, resource as r\n"
             "print(*r.getrlimit(r.RLIMIT_NOFILE))\n"
             "fd = os.open('output', os.O_CREAT | os.O_WRONLY, 0o600)\n"
             "print(os.write(fd, b'x' * 1024))\n"
             "os.close(fd)")
    p = subprocess.run([*command, "-o", "64", "-f128", sys.executable, "-c", probe],
                       cwd=work, capture_output=True, timeout=10)
    expected = f"64 {before[1]}\n128\n".encode()
    assert (p.returncode, p.stdout, p.stderr) == (0, expected, b""), p
    assert Path(work, "output").read_bytes() == b"x" * 128
    assert resource.getrlimit(resource.RLIMIT_NOFILE) == before
    for bad in [["-o", "-1"], ["-c", "2147483648"], ["-t", "bad"], ["-x"]]:
        p = subprocess.run([*command, *bad, "sh", "-c", "touch ran"],
                           cwd=work, capture_output=True, timeout=5)
        assert p.returncode and p.stderr and not Path(work, "ran").exists(), p
