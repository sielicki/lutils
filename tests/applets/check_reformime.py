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
    (out / "dangling").symlink_to(Path(tmp, "outside"))

    def run(message, prefix="out/"):
        return subprocess.run([sys.argv[1], "reformime", "-x", prefix], cwd=tmp,
                              input=message, capture_output=True, timeout=5)

    def extract(name, payload=b"YWJj"):
        message = (b'Content-Disposition: inline; filename="' + name +
                   b'"\r\nContent-Transfer-Encoding: base64\r\n\r\n' + payload + b"\r\n")
        return run(message)

    for name in [b"original", b"alias", b"dangling", b"../outside", b"/absolute",
                 b"bad\0name", b".", b"..", b"", b"back\\slash"]:
        p = extract(name)
        assert p.returncode == 1 and p.stderr and not p.stdout, p
    for data in [b"!", b"YQ==YWJj"]:
        p = extract(b"bad", data)
        assert p.returncode == 1 and p.stderr and not p.stdout, p
    assert original.read_bytes() == b"keep"
    assert (out / "alias").is_symlink() and (out / "dangling").is_symlink()
    assert not Path(tmp, "outside").exists()
    assert {p.name for p in out.iterdir()} == {"original", "alias", "dangling"}

    # A quoted parameter cannot supply the extraction name. Preserve the
    # exact line endings of the 7bit body even before a multipart delimiter.
    mixed = (b"Content-Type: multipart/mixed; boundary=part\r\n\r\n--part\r\n"
             b'Content-Disposition: inline; name="x; filename=wrong; y"; filename=right\r\n'
             b"Content-Transfer-Encoding: 7bit\r\n\r\none\r\ntwo\r\n")
    p = run(mixed + b"--part--\r\n")
    assert (p.returncode, p.stdout, p.stderr) == (0, b"", b""), p
    assert (out / "right").read_bytes() == b"one\r\ntwo\r\n"
    assert not (out / "wrong").exists()

    # A missing separator in a later part must fail before any files are opened.
    p = run(mixed + b"--part\r\nContent-Disposition: inline; filename=bad\r\n--part--\r\n",
            "invalid-")
    assert p.returncode == 1 and p.stderr and not p.stdout, p
    assert not list(Path(tmp).glob("invalid-*"))

    # BusyBox interprets the closing boundary after a final Base64 part as
    # another header and creates a spurious timestamp-named file. Check
    # the complete directory against the intended two-part message here.
    message = b'Mime-Version: 1.0\nContent-Type: multipart/mixed; boundary="fixture"\n\n'
    for name, content in [(b"first", b"\x00\xff"), (b"second", b"second\n")]:
        message += (b'--fixture\nContent-Type: application/octet-stream\n'
                    b'Content-Disposition: inline; filename="' + name +
                    b'"\nContent-Transfer-Encoding: base64\n\n' + base64.encodebytes(content) + b"\n")
    message += b"--fixture--\n\n"
    # Neither the first boundary nor a payload before a later blank line is
    # a header. Dropping either separator must leave both files uncreated.
    for malformed in (message.replace(b"\n\n--fixture", b"\n--fixture", 1),
                      message.replace(b"base64\n\n", b"base64\n", 1)):
        p = run(malformed, "invalid-")
        assert p.returncode == 1 and p.stderr and not p.stdout, p
        assert not list(Path(tmp).glob("invalid-*"))
    p = run(message, "out-")
    assert (p.returncode, p.stdout, p.stderr) == (0, b"", b""), p
    files = {path.name: path.read_bytes() for path in Path(tmp).glob("out-*")}
    assert files == {"out-first": b"\x00\xff", "out-second": b"second\n"}, files
    p = extract(b"two words")
    assert p.returncode == 0 and (out / "two words").read_bytes() == b"abc", p
