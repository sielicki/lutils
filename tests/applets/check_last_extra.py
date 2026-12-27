# SPDX-License-Identifier: Apache-2.0
"""Check last's row limit against a private Linux wtmp file."""
import struct
import subprocess
import sys
import tempfile


def run(*args, status=0):
    p = subprocess.run([sys.argv[1], "last", *args], capture_output=True, timeout=5)
    assert p.returncode == status, (args, p.returncode, p.stderr)
    assert bool(p.stderr) == bool(status), (args, p.stderr)
    return p.stdout


with tempfile.NamedTemporaryFile() as f:
    # Linux x86-64 utmpx records, with a logout between the newest logins.
    for kind, user in [(7, b"alice"), (7, b"bob"), (8, b"bob"), (7, b"carol")]:
        f.write(struct.pack("<h6x32s4x32s308x", kind, b"tty1", user))
    f.flush()

    rows = run("-f", f.name).splitlines(keepends=True)
    assert [row.split(b"\t")[0] for row in rows] == [b"carol", b"bob", b"alice"]
    assert run("-n", "2", "-f", f.name) == b"".join(rows[:2])
    assert run("-f", f.name, "-n1") == rows[0]
    assert run("--limit=1", "-f", f.name) == rows[0]
    assert run("-f", f.name, "--limit", "0") == b"".join(rows)
    assert run("-f", f.name, "-n", "4") == b"".join(rows)
    for args in [("-n",), ("-n", "bad"), ("--limit=2147483648",)]:
        assert run("-f", f.name, *args, status=1) == b""
