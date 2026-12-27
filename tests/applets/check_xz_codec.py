# SPDX-License-Identifier: Apache-2.0
"""Check XZ and LZMA-alone interoperability with Python's lzma module."""
import lzma
from pathlib import Path
import random
import subprocess
import sys
import tempfile


def run(*args, data=b"", status=0):
    result = subprocess.run([sys.argv[1], *args], input=data, capture_output=True, timeout=10)
    assert result.returncode == status and bool(result.stderr) == bool(status), (
        args, result.returncode, result.stderr)
    return result.stdout


# Exercise long overlapping matches, executable code and incompressible LZMA2 chunks.
with Path(sys.executable).open("rb") as executable:
    binary = bytes(range(256)) * 257 + executable.read(65536)
noise = random.Random(42).randbytes(65537)
for tool, fmt, codec in (("xz", lzma.FORMAT_XZ, lzma.FILTER_LZMA2),
                         ("lzma", lzma.FORMAT_ALONE, lzma.FILTER_LZMA1)):
    for payload in (b"", noise, binary):
        stream = lzma.compress(payload, format=fmt)
        assert run(tool, "-dc", data=stream) == payload, (tool, len(payload))
        encoded = run(tool, data=payload)
        decoder = lzma.LZMADecompressor(format=fmt)
        assert decoder.decompress(encoded) == payload and decoder.eof and not decoder.unused_data
        assert run(tool, "-d", data=encoded) == payload, (tool, len(payload))

    with tempfile.TemporaryDirectory() as work:
        source = Path(work, "plain")
        source.write_bytes(binary)
        assert run(tool, source, status=1) == b""
        assert run(tool, "-", source, data=b"first", status=1) == b""
        encoded = run(tool, "-kc", source)
        assert lzma.decompress(encoded, format=fmt) == binary
        assert source.read_bytes() == binary and list(Path(work).iterdir()) == [source]

        # A later error leaves earlier output intact. Test mode never emits bytes.
        first = Path(work, "first")
        first.write_bytes(encoded)
        assert run(tool, "-dc", first, source, status=1) == binary
        assert run(tool, "-tc", first, source, status=1) == b""

    # Non-default literal contexts and position bits, with a small dictionary.
    filters = [{"id": codec, "dict_size": 4096, "lc": 2, "lp": 1, "pb": 1}]
    custom = lzma.compress(binary, format=fmt, filters=filters)
    assert run(tool, "-dc", data=custom) == binary, tool
    assert run(tool, "-t", data=custom) == b""

    # Damage the XZ header CRC without touching the magic, or invalidate LZMA properties.
    damaged = bytearray(custom)
    if fmt == lzma.FORMAT_XZ:
        damaged[8] ^= 1
    else:
        damaged[0] = 0xff
    for bad in (damaged, custom[:-8]):
        for flag in ("-dc", "-t"):
            assert run(tool, flag, data=bad, status=1) == b"", (tool, flag)

for check in (lzma.CHECK_NONE, lzma.CHECK_CRC32, lzma.CHECK_CRC64):
    stream = bytearray(lzma.compress(binary, format=lzma.FORMAT_XZ, check=check))
    assert run("xzcat", data=stream) == binary, check
    if check != lzma.CHECK_NONE:
        # The footer's backward size locates the index just after the last block check.
        index_size = (int.from_bytes(stream[-8:-4], "little") + 1) * 4
        stream[-12 - index_size - 1] ^= 1
        assert run("xz", "-dc", data=stream, status=1) == b"", check

# Check that tar creates a single XZ stream containing the same raw archive.
with tempfile.TemporaryDirectory() as work:
    Path(work, "data").write_bytes(binary + noise)
    raw = run("tar", "-cf", "-", "-C", work, "data")
    encoded = run("tar", "-cJf", "-", "-C", work, "data")
    decoder = lzma.LZMADecompressor(format=lzma.FORMAT_XZ)
    assert decoder.decompress(encoded) == raw and decoder.eof and not decoder.unused_data
    assert run("xzcat", data=encoded) == raw
