# SPDX-License-Identifier: Apache-2.0
from binascii import crc32
import bz2
from io import BytesIO
import lzma
from pathlib import Path
from struct import pack
import subprocess
import sys
import tempfile
from unittest.mock import patch
import zipfile


class Pipe(BytesIO):
    """Make ZipFile emit post-data descriptors instead of rewriting headers."""

    def seek(self, *args):
        raise OSError("not seekable")


def single_member(method, packed, plain, flags=0):
    """Wrap a compressed stream when zipfile cannot write that method or header."""
    fields = pack("<5H3I2H", 63, flags, method, 0, 33, crc32(plain), len(packed), len(plain), 1, 0)
    local = b"PK\x03\x04" + fields + b"x" + packed
    central = b"PK\x01\x02\x3f\x03" + fields + bytes(14) + b"x"
    end = b"PK\x05\x06" + pack("<4H2IH", 0, 0, 1, 1, len(central), len(local), 0)
    return local + central + end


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

    for method in (zipfile.ZIP_BZIP2, zipfile.ZIP_LZMA):
        stream = Pipe()
        with zipfile.ZipFile(stream, "w", method) as archive:
            archive.writestr("empty", b"")
            archive.writestr("binary", binary)
        check(["-p", "-"], stream.getvalue(), stdout=binary)
        check(["-t", "-"], stream.getvalue())

    # A single Zstandard run-length block, and one LZMA zero literal without
    # an end marker. Method 20 was the original Zstandard identifier.
    zstd = bytes.fromhex("28 b5 2f fd 20 10 83 00 00 41")
    literal = bytes.fromhex("09 04 05 00 5d 00 00 80 00") + bytes(6)
    for method, packed, plain in [
        (12, bz2.compress(binary), binary),
        (14, literal, b"\x00"),
        (20, zstd, b"A" * 16),
        (93, zstd, b"A" * 16),
        (95, lzma.compress(binary, format=lzma.FORMAT_XZ), binary),
    ]:
        check(["-p", "-"], single_member(method, packed, plain), stdout=plain)
        check(["-p", "-"], single_member(method, packed[:-1], plain), 1)
        check(["-t", "-"], single_member(method, packed, plain[:-1] + b"!"), 1)
    check(["-p", "-"], single_member(14, literal, b"\x00", flags=2), 1)
    check(["-p", "-"], single_member(14, literal[:2] + b"\x05\x01" + literal[4:], b"\x00"), 1)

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


def zip_members(*members):
    output = BytesIO()
    with zipfile.ZipFile(output, "w") as archive:
        for name, payload in members:
            archive.writestr(name, payload)
    return output.getvalue()


def unix_member(name, mode):
    info = zipfile.ZipInfo(name)
    info.create_system = 3
    info.external_attr = mode << 16
    return info


with tempfile.TemporaryDirectory() as temporary:
    root = Path(temporary)
    out = root / "out"
    out.mkdir()
    source = root / "in.zip"

    def extract(data, *names, code=0):
        source.write_bytes(data)
        result = subprocess.run([*runner, "-q", "../in.zip", *names], cwd=out,
                                capture_output=True, timeout=10, umask=0o022)
        assert result.returncode == code and bool(result.stderr) == bool(code), result
        assert result.stdout == b"" and source.read_bytes() == data, result

    # Validate every selected name before creating even the first file.
    for unsafe in ["..", "../outside", "a/../outside", str(root / "outside"),
                   "a\\outside", "C:/outside", "a\nname", "./ok",
                   unix_member("link", 0o120777), unix_member("fifo", 0o010644)]:
        extract(zip_members(("ok", b"first"), (unsafe, b"../outside")), code=1)
        assert not list(out.iterdir()) and not (root / "outside").exists()

    for names in [("a", "a-", "a/b"), ("a/b", "a-", "a")]:
        extract(zip_members(*[(name, b"conflict") for name in names]), code=1)
        assert not list(out.iterdir())

    extract(stored.replace(b"newdir/member", b"newdir/\0ember"), code=1)
    extract(stored.replace(b"payload", b"changed"), code=1)
    assert not list(out.iterdir())

    outside = root / "outside"
    outside.mkdir()
    (out / "newdir").symlink_to(outside)
    extract(stored, code=1)
    assert not list(outside.iterdir())
    (out / "newdir").unlink()

    target = out / "newdir/member"
    target.parent.mkdir()
    target.symlink_to(outside / "missing")
    extract(stored, code=1)
    assert target.is_symlink() and not list(outside.iterdir())
    target.unlink()
    target.write_bytes(b"keep")
    extract(stored, code=1)
    assert target.read_bytes() == b"keep"

    target.parent.chmod(0o750)
    extract(zip_members((unix_member("newdir/", 0o040777), b""),
                        (unix_member("fresh/", 0o040750), b""),
                        (unix_member("fresh/tool", 0o106755), binary)))
    assert target.parent.stat().st_mode & 0o777 == 0o750
    assert (out / "fresh").stat().st_mode & 0o777 == 0o750
    assert (out / "fresh/tool").stat().st_mode & 0o7777 == 0o755
    assert (out / "fresh/tool").read_bytes() == binary
    # ZIP still honors the caller's umask and strips all special bits.
    extract(zip_members((unix_member("masked/", 0o047777), b""),
                        (unix_member("masked/file", 0o106666), b"data")))
    assert (out / "masked").stat().st_mode & 0o7777 == 0o755
    assert (out / "masked/file").stat().st_mode & 0o7777 == 0o644
    extract(zip_members(("private/sub/file", b"data"),
                        (unix_member("private/sub/", 0o040750), b""),
                        (unix_member("private/", 0o040700), b"")))
    assert (out / "private").stat().st_mode & 0o777 == 0o700
    assert (out / "private/sub").stat().st_mode & 0o777 == 0o750
    assert (out / "private/sub/file").read_bytes() == b"data"
    extract(streamed, "雪")
    assert (out / "雪").read_bytes() == b"last"
