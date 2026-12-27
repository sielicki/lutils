# SPDX-License-Identifier: Apache-2.0
"""Round-trip named inputs and exercise failures before publication."""
import bz2
import gzip
import os
from pathlib import Path
import resource
import signal
import stat
import struct
import subprocess
import sys
import tempfile


def limit_writes():
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (17, 17))


def run(*args, status=0, **kwargs):
    result = subprocess.run([sys.argv[1], *args], cwd=root, capture_output=True,
                            timeout=10, umask=0o077, **kwargs)
    assert (result.returncode, result.stdout, bool(result.stderr)) == (status, b"", bool(status)), result


def metadata(path):
    st = path.stat()
    return stat.S_IMODE(st.st_mode), st.st_uid, st.st_gid, st.st_atime_ns, st.st_mtime_ns


def read_acl(uid):
    # The group bits are a mask for a named user. The owning group has no access.
    unused = 0xFFFFFFFF
    entries = [(1, 6, unused), (2, 4, uid), (4, 0, unused), (16, 4, unused), (32, 0, unused)]
    return struct.pack("<I", 2) + b"".join(struct.pack("<HHI", *entry) for entry in entries)


data = bytes(range(256)) * 32
for encoder, decoder, suffix, decompress in [
        ("gzip", "gunzip", ".gz", gzip.decompress),
        ("bzip2", "bunzip2", ".bz2", bz2.decompress)]:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        src = root / "src"
        packed = src.with_suffix(suffix)
        src.write_bytes(data)
        src.chmod(0o640)
        os.utime(src, ns=(1600000000123456789, 1600000000987654321))

        original = metadata(src)
        run(encoder, "-k", src)
        assert metadata(packed) == original
        encoded = packed.read_bytes()
        assert decompress(encoded) == src.read_bytes() == data
        run(decoder, packed, status=1)
        assert src.read_bytes() == data and packed.read_bytes() == encoded
        src.unlink()
        run(encoder, "-t", packed)
        assert packed.read_bytes() == encoded and not src.exists()
        original = metadata(packed)
        run(decoder, "-k", packed)
        assert metadata(src) == original
        assert src.read_bytes() == data and packed.read_bytes() == encoded
        packed.unlink()

        run(encoder, src)
        assert not src.exists() and decompress(packed.read_bytes()) == data
        run(decoder, packed)
        assert not packed.exists() and src.read_bytes() == data

        # Failed writes cannot remove the input or leave a partial result.
        run(encoder, src, status=1, preexec_fn=limit_writes)
        assert list(root.iterdir()) == [src] and src.read_bytes() == data
        packed.write_bytes(encoded[:-4])
        src.unlink()
        run(decoder, packed, status=1)
        assert list(root.iterdir()) == [packed] and packed.read_bytes() == encoded[:-4]
        packed.unlink()

        src.write_bytes(data)
        packed.symlink_to("missing")
        run(encoder, src, status=1)
        assert packed.is_symlink() and not (root / "missing").exists()
        assert src.read_bytes() == data
        packed.unlink()
        alias = root / "alias"
        alias.symlink_to(src)
        run(encoder, alias, status=1)
        assert alias.is_symlink() and not alias.with_suffix(suffix).exists()
        alias.unlink()
        os.link(src, alias)
        run(encoder, src, status=1)
        assert src.samefile(alias) and not packed.exists()
        alias.unlink()
        os.mkfifo(alias)
        run(encoder, alias, status=1)
        assert alias.is_fifo() and not alias.with_suffix(suffix).exists()
        alias.unlink()

        if sys.platform.startswith("linux"):
            access = "system.posix_acl_access"
            os.setxattr(root, "system.posix_acl_default", read_acl(12345))
            run(encoder, "-k", src)
            assert access not in os.listxattr(packed)
            packed.unlink()
            os.setxattr(src, access, read_acl(23456))
            run(encoder, src)
            assert os.getxattr(packed, access) == read_acl(23456)
            run(decoder, packed)
            assert os.getxattr(src, access) == read_acl(23456)
            assert src.read_bytes() == data
