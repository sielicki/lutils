# SPDX-License-Identifier: Apache-2.0
from io import BytesIO
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch
import zipfile


class Pipe(BytesIO):
    """Make ZipFile emit post-data descriptors instead of rewriting headers."""

    def seek(self, *args):
        raise OSError("not seekable")


stream = BytesIO()
with zipfile.ZipFile(stream, "w") as archive:
    archive.writestr("newdir/member", b"payload")
stored = stream.getvalue()

with tempfile.TemporaryDirectory() as directory:
    runner = [str(Path(sys.argv[1]).resolve()), "unzip"]

    def check(options, data, code=0, stdout=b""):
        result = subprocess.run([*runner, *options], input=data, cwd=directory,
                                capture_output=True, timeout=10)
        assert result.returncode == code and bool(result.stderr) == bool(code), result
        assert result.stdout == stdout, result
        assert not list(Path(directory).iterdir())

    check(["-p", "-"], stored, stdout=b"payload")
    check(["-t", "-"], stored.replace(b"payload", b"changed"), 1)
    check(["-p", "-"], b"bad archive", 1)
    check(["-"], stored, 1)
    check(["-p", "-"], stored[:-1], 1)
    check(["-p", "-"], stored.replace(b"member", b"other!", 1), 1)
    check(["-p", "-"], b"executable" + stored, stdout=b"payload")
    check(["-p", "-", "member"], stored)

    # A whole end record in the comment must neither hide members nor reject
    # the enclosing archive, even if the decoy claims a nonexistent disk.
    for disk in [0, 1]:
        comment = b"PK\x05\x06" + bytes([disk]) + bytes(17)
        commented = stored[:-2] + len(comment).to_bytes(2, "little") + comment
        check(["-p", "-"], commented, stdout=b"payload")
        check(["-p", "-"], b"executable" + commented, stdout=b"payload")
    check(["-t", "-"], b"PK\x05\x06\x01" + bytes(17), 1)

    # A forged offset, compressed size, or encryption bit must never reach stdout.
    central = stored.index(b"PK\x01\x02")
    for edits in [[(central + 42, 255)], [(18, 255), (central + 20, 255)],
                  [(6, 1), (central + 8, 1)]]:
        broken = bytearray(stored)
        for offset, value in edits:
            broken[offset] = value
        check(["-p", "-"], broken, 1)

    stream = Pipe()
    binary = bytes(range(256)) * 4
    with zipfile.ZipFile(stream, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("dir/../literal", binary)
        archive.writestr("雪", b"last", compress_type=zipfile.ZIP_STORED)
        archive.comment = b"archive comment PK\x05\x06"
    streamed = stream.getvalue()
    check(["-pq", "-", "雪", "dir/../literal"], streamed, stdout=binary + b"last")
    check(["-qt", "-"], streamed)
    damaged = streamed.replace(b"last", b"lost")
    check(["-p", "-"], damaged, 1, binary)
    check(["-p", "-", "dir/../literal"], damaged, stdout=binary)
    check(["-t", "-", "雪"], damaged, 1)
    descriptor = streamed.index(b"PK\x07\x08")
    bad_crc = bytearray(streamed)
    bad_crc[descriptor + 4] ^= 1
    check(["-p", "-"], bad_crc, 1)

    # Exercise ZIP64 local and central fields, descriptor widths and locator
    # without allocating a multi-gigabyte archive.
    stream = Pipe()
    with patch.object(zipfile, "ZIP64_LIMIT", 16):
        with zipfile.ZipFile(stream, "w", zipfile.ZIP_DEFLATED) as archive:
            archive.writestr("large", binary)
            archive.writestr("empty", b"")
    wide = stream.getvalue()
    assert b"PK\x06\x06" in wide
    check(["-p", "-"], wide, stdout=binary)
    check(["-p", "-"], b"executable" + wide, stdout=binary)
    check(["-t", "-"], wide.replace(b"PK\x06\x06", b"bad!", 1), 1)
    locator = wide.rindex(b"PK\x06\x07")
    bad_offset = bytearray(wide)
    bad_offset[locator + 8] ^= 1
    check(["-t", "-"], b"executable" + bad_offset, 1)

    # The ZIP64 end record can extend beyond its 56-byte fixed portion.
    extended = bytearray(wide)
    record = wide.rindex(b"PK\x06\x06")
    extra = b"\xff\xff\x01\x00\x00\x00x"
    extended[record + 4:record + 12] = (44 + len(extra)).to_bytes(8, "little")
    extended[locator:locator] = extra
    check(["-p", "-"], b"executable" + extended, stdout=binary)
