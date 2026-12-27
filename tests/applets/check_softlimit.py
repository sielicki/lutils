# SPDX-License-Identifier: Apache-2.0
"""Check actual caps, the hard ceiling and the parent's unchanged limits."""

from pathlib import Path
import resource
import subprocess
import sys
import tempfile


def restrict_child():
    resource.setrlimit(resource.RLIMIT_NOFILE, (32, 64))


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

    # A request above the inherited soft limit must leave it in place,
    # even when the hard ceiling would permit the increase.
    limits = "import resource as r; print(*r.getrlimit(r.RLIMIT_NOFILE))"
    for flags, soft in [([], 32), (["-o24"], 24), (["-o48"], 32), (["-o96"], 32)]:
        p = subprocess.run([*command, *flags, sys.executable, "-c", limits],
                           cwd=work, capture_output=True, timeout=10, preexec_fn=restrict_child)
        assert (p.returncode, p.stdout, p.stderr) == (0, f"{soft} 64\n".encode(), b""), p
    assert resource.getrlimit(resource.RLIMIT_NOFILE) == before
    for bad in [["-o", "-1"], ["-c", "2147483648"], ["-t", "bad"], ["-x"]]:
        p = subprocess.run([*command, *bad, "sh", "-c", "touch ran"],
                           cwd=work, capture_output=True, timeout=5)
        assert p.returncode and p.stderr and not Path(work, "ran").exists(), p
