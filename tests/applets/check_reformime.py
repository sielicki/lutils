# SPDX-License-Identifier: Apache-2.0
"""Reject invalid filenames, conflicting files and invalid payloads."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    out = Path(tmp, "out")
    out.mkdir()
    original = out / "original"
    original.write_bytes(b"keep")
    (out / "alias").symlink_to(original)

    def extract(name, payload=b"YWJj"):
        message = (b'Content-Disposition: inline; filename="' + name +
                   b'"\r\nContent-Transfer-Encoding: base64\r\n\r\n' + payload + b"\r\n")
        return subprocess.run([sys.argv[1], "reformime", "-x", "out/"], cwd=tmp,
                              input=message, capture_output=True, timeout=5)

    for name in [b"original", b"alias", b"../outside", b"/absolute", b"bad\0name", b"."]:
        p = extract(name)
        assert p.returncode == 1 and p.stderr and not p.stdout, p
    for data in [b"!", b"YQ==YWJj"]:
        p = extract(b"bad", data)
        assert p.returncode == 1 and p.stderr and not p.stdout, p
    assert original.read_bytes() == b"keep"
    assert not Path(tmp, "outside").exists() and not (out / "bad").exists()
    p = extract(b"two words")
    assert p.returncode == 0 and (out / "two words").read_bytes() == b"abc", p
