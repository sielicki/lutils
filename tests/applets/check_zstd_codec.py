# SPDX-License-Identifier: Apache-2.0
"""Check tar's zstd reader and writer against the system zstd command."""

import io
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile


def run(*args, data=b"", cwd=None, status=0):
    result = subprocess.run(args, input=data, cwd=cwd, capture_output=True, timeout=10)
    assert result.returncode == status and bool(result.stderr) == bool(status), result
    return result.stdout


tar = [sys.argv[1], "tar"]
magic = b"\x28\xb5\x2f\xfd"
# Vary the literals and repeat binary data across the 128 KiB block boundary.
content = b"".join(b"record %06d\n" % i for i in range(4096)) + bytes(range(256)) * 600
with tempfile.TemporaryDirectory() as work:
    source = Path(work, "payload")
    source.write_bytes(content)
    plain = Path(work, "plain.tar")
    with tarfile.open(plain, "w", format=tarfile.USTAR_FORMAT) as archive:
        archive.add(source, arcname=source.name)

    # A pipe gives zstd an unknown input size. The descriptor specifies a
    # checksum and a window byte, then the first block has type 2 (compressed).
    frame = run("zstd", "-qc", "--check", data=plain.read_bytes())
    assert frame.startswith(magic) and frame[4] == 0x04
    assert (frame[6] >> 1) & 3 == 2
    assert run(*tar, "-xOf", "-", data=frame) == content

    # A regular file also exercises the declared content size without a checksum.
    sized = run("zstd", "-qc", "--no-check", plain)
    assert run(*tar, "--zstd", "-xOf", "-", data=sized) == content

    dest = Path(work, "extract")
    dest.mkdir()
    damaged = frame[:-1] + bytes([frame[-1] ^ 1])
    for invalid in (damaged, frame[:-1]):
        assert run(*tar, "-xf", "-", data=invalid, cwd=dest, status=1) == b""
        assert not list(dest.iterdir())

    encoded = run(*tar, "--zstd", "-cf", "-", source.name, cwd=work)
    assert encoded.startswith(magic)
    assert run(*tar, "-xOf", "-", data=encoded) == content
    decoded = run("zstd", "-qdc", data=encoded)
    with tarfile.open(fileobj=io.BytesIO(decoded), mode="r:") as archive:
        assert archive.getnames() == [source.name]
        assert archive.extractfile(source.name).read() == content
