# SPDX-License-Identifier: Apache-2.0
"""Reject invalid filenames, conflicting files and invalid payloads."""
from pathlib import Path
import base64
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
    # BusyBox interprets the closing boundary after a final Base64 part as
    # another header and creates a spurious timestamp-named file. Check
    # the complete directory against the intended two-part message here.
    message = b'Mime-Version: 1.0\nContent-Type: multipart/mixed; boundary="fixture"\n\n'
    for name, content in [(b"first", b"\x00\xff"), (b"second", b"second\n")]:
        message += (b'--fixture\nContent-Type: application/octet-stream\n'
                    b'Content-Disposition: inline; filename="' + name +
                    b'"\nContent-Transfer-Encoding: base64\n\n' + base64.encodebytes(content) + b"\n")
    p = subprocess.run([sys.argv[1], "reformime", "-x", "out-"], cwd=tmp,
                       input=message + b"--fixture--\n\n", capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (0, b"", b""), p
    files = {path.name: path.read_bytes() for path in Path(tmp).glob("out-*")}
    assert files == {"out-first": b"\x00\xff", "out-second": b"second\n"}, files
    p = extract(b"two words")
    assert p.returncode == 0 and (out / "two words").read_bytes() == b"abc", p
