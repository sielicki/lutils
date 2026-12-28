# SPDX-License-Identifier: Apache-2.0
"""Cross-decode with the independent compressor from the pinned Nix shell."""

import os
from pathlib import Path
import random
import struct
import subprocess
import tempfile
import zlib

ours = [str(Path("bazel-bin/bin/lzop").resolve())]
busybox = [os.path.join(os.environ["LUTILS_BUSYBOX_BIN"], "busybox"), "lzop"]


def run(cmd, *args, data=b"", cwd=None, ok=True):
    result = subprocess.run([*cmd, *args], input=data, capture_output=True, timeout=20, cwd=cwd)
    assert (result.returncode == 0) == ok, (cmd, args, result.stderr[:200])
    if not ok:
        assert result.stderr and not result.stdout
    return result.stdout


def checked_member(raw, packed):
    # Independently frame a block with a CRC header, an extra field and all
    # four data checksums. BusyBox's normal encoder doesn't select these.
    fields = struct.pack(">HHHBBIIIIB", 0x1030, 0x20A0, 0x940, 1, 5, 0x03001343, 0, 0, 0, 0)
    extra = struct.pack(">I", 4) + b"abcd"
    header = b"\x89LZO\0\r\n\x1a\n" + fields + struct.pack(">I", zlib.crc32(fields))
    header += extra + struct.pack(">I", zlib.crc32(extra))
    sizes = struct.pack(">II", len(raw), len(packed))
    checks = struct.pack(">IIII", zlib.adler32(raw), zlib.crc32(raw),
                         zlib.adler32(packed), zlib.crc32(packed))
    return header + sizes + checks + packed + bytes(4), len(header) + len(sizes)


# One literal, a long overlapping match, then two trailing literals.
raw = b"A" * 41 + b"XY"
member, checks_start = checked_member(raw, bytes([18, 65, 32, 7, 2, 0, 88, 89, 17, 0, 0]))
assert run(ours, "-dc", data=member * 2) == raw * 2
for offset in [-12, 0, 4, 8, 12]:
    mutated = bytearray(member)
    mutated[checks_start + offset] ^= 1
    run(ours, "-dc", data=mutated, ok=False)


rng = random.Random(0x1A0)
samples = [b"", bytes(range(256)), b"A" * 65536, b"same phrase\n" * 26000,
           rng.randbytes(262145), rng.randbytes(24000) * 3]
samples += [b"x" * n + rng.randbytes(n) + b"z" * n for n in (3, 4, 18, 19, 33, 34, 238, 239, 288)]
for payload in samples:
    packed = run(ours, "-c", data=payload)
    assert run(busybox, "-dc", data=packed) == payload
    assert run(ours, "-dc", data=run(busybox, "-c", data=payload)) == payload
    assert run(ours, "-t", data=packed) == b""
    if payload == samples[2]:
        assert len(packed) < len(payload) // 10

packed = run(ours, "-c", data=samples[2])
for index in (0, 12, 34, 39, 42, 46, 50, len(packed) - 6, len(packed) - 1):
    damaged = bytearray(packed)
    damaged[index] ^= 0x40
    run(ours, "-dc", data=damaged, ok=False)
for index in (0, 9, 32, 40, 48, len(packed) - 1):
    run(ours, "-t", data=packed[:index], ok=False)

with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "input"
    path.write_bytes(samples[3])
    run(ours, "input", cwd=tmp)
    assert path.read_bytes() == samples[3]
    run(ours, "-d", "input.lzo", cwd=tmp, ok=False)
    assert path.read_bytes() == samples[3]
    path.unlink()
    run(ours, "-d", "input.lzo", cwd=tmp)
    assert path.read_bytes() == samples[3] and path.with_suffix(".lzo").exists()

print(f"lzop passed {len(samples)} two-way BusyBox transfers, corruption and file checks.")

subprocess.run(["python3", "tests/source_busybox_probe.py"], check=True)
