# SPDX-License-Identifier: Apache-2.0
"""Compare ordinary extraction with GNU tar and reject unsafe members in a scratch tree."""

import gzip
import io
import os
from pathlib import Path
import stat
import subprocess
import sys
import tarfile
import tempfile
import time


def archive(name, content=b"hello\n", mode=0o640, kind=tarfile.REGTYPE):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.USTAR_FORMAT) as out:
        member = tarfile.TarInfo(name)
        member.mode = mode
        member.type = kind
        member.size = len(content)
        if kind in (tarfile.SYMTYPE, tarfile.LNKTYPE):
            member.linkname = "hello.txt"
        out.addfile(member, io.BytesIO(content))
    return buf.getvalue()


def extract(command, cwd, *args, data=b"", mask=0o022, status=0):
    result = subprocess.run(
        [*command, "-xf", *args], cwd=cwd, input=data, umask=mask,
        capture_output=True, timeout=10,
    )
    assert result.returncode == status and not result.stdout, result
    assert bool(result.stderr) == bool(status), result


applet = [sys.argv[1], "tar"]
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    work = root / "work"
    for command, directory in [(["tar"], root / "reference"), (applet, work)]:
        directory.mkdir()
        (directory / "archive.tar").write_bytes(archive("hello.txt"))
        extract(command, directory, "archive.tar")
        target = directory / "hello.txt"
        assert target.read_bytes() == b"hello\n"
        assert stat.S_IMODE(target.stat().st_mode) == 0o640

    binary = bytes(range(256)) * 3
    extract(applet, work, "-", "binary", data=archive("binary", binary, 0o7777), mask=0o027)
    assert (work / "binary").read_bytes() == binary
    assert stat.S_IMODE((work / "binary").stat().st_mode) == 0o750

    # Even with -p, no archive may grant set-ID or sticky bits. --touch
    # leaves the kernel's own timestamps on files and delayed directories.
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as out:
        for name, kind, mode in [("shared/", tarfile.DIRTYPE, 0o7777),
                                 ("shared/item", tarfile.REGTYPE, 0o6666)]:
            info = tarfile.TarInfo(name)
            info.type, info.mode, info.mtime = kind, mode, 42
            out.addfile(info)
    for option, modes in [("-p", (0o777, 0o666)), ("--same-permissions", (0o777, 0o666)),
                          ("--no-same-permissions", (0o750, 0o640))]:
        dest = root / ("mode-" + option)
        dest.mkdir()
        before = time.time() - 2
        extract(applet, dest, "-", "--touch", option, data=buf.getvalue(), mask=0o027)
        for name, mode in zip(["shared", "shared/item"], modes):
            info = (dest / name).stat()
            assert stat.S_IMODE(info.st_mode) == mode
            assert before <= info.st_mtime <= time.time() + 2

    # Explicit parents can come after their children. Do not confuse such
    # parents with directories already present before extraction.
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as out:
        item = tarfile.TarInfo("private/sub/item")
        item.mode, item.size = 0o644, len(binary)
        out.addfile(item, io.BytesIO(binary))
        for name, mode in [("private/sub/", 0o710), ("private/", 0o700)]:
            folder = tarfile.TarInfo(name)
            folder.type, folder.mode, folder.mtime = tarfile.DIRTYPE, mode, 42
            out.addfile(folder)
    for preexisting in [False, True]:
        dest = root / f"child-first-{preexisting}"
        dest.mkdir()
        folder = dest / "private"
        if preexisting:
            folder.mkdir()
            folder.chmod(0o750)
        extract(applet, dest, "-", "-p", data=buf.getvalue(), mask=0o777)
        assert stat.S_IMODE(folder.stat().st_mode) == (0o750 if preexisting else 0o700)
        if not preexisting:
            assert folder.stat().st_mtime == 42
        assert stat.S_IMODE((folder / "sub").stat().st_mode) == 0o710
        assert (folder / "sub").stat().st_mtime == 42
        assert stat.S_IMODE((folder / "sub/item").stat().st_mode) == 0o644
        assert (folder / "sub/item").read_bytes() == binary

    extract(applet, work, "-", "-pm", data=archive("hello.txt", b"replace", 0o7777), status=1)
    assert (work / "hello.txt").read_bytes() == b"hello\n"
    assert stat.S_IMODE((work / "hello.txt").stat().st_mode) == 0o640

    # Exercise multiple decompressor buffer reallocations, including embedded NUL.
    large = binary * 256
    extract(applet, work, "-", data=gzip.compress(archive("large", large)))
    assert (work / "large").read_bytes() == large
    extract(applet, work, "-", data=b"\x1f\x8b\x08", status=1)

    outside = root / "outside"
    (work / "nested").mkdir()
    for name in ["flat", "nested/file", "nested/" + "n" * 100, "other"]:
        (work / name).write_bytes(b"keep")
    (work / "alias").symlink_to(outside)
    before = set(root.rglob("*"))
    for name in ["../outside", str(outside), ".", "..", "./flat", "nested/file",
                 "nested/" + "n" * 100, "nested/../../outside", "alias/file", "hidden\0tail", "control\n", "alias", "hello.txt"]:
        extract(applet, work, "-", data=archive(name, b"replacement"), status=1)
    for kind in [tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.DIRTYPE]:
        extract(applet, work, "-", data=archive("other", b"", kind=kind), status=1)
    extract(applet, work, "-", data=archive("partial")[:514], status=1)
    assert set(root.rglob("*")) == before
    assert (work / "alias").is_symlink() and not outside.exists()
    assert (work / "hello.txt").read_bytes() == b"hello\n"
    assert stat.S_IMODE((work / "hello.txt").stat().st_mode) == 0o640
    for name in ["flat", "nested/file", "nested/" + "n" * 100, "other"]:
        assert (work / name).read_bytes() == b"keep"

    outside.mkdir()
    extract(applet, work, "-", data=archive("alias/escaped"), status=1)
    assert not (outside / "escaped").exists()

    # Successful extraction into new directories, including USTAR prefixes.
    for name in ["./plain", "tree/file", "tree/" + "n" * 100]:
        extract(applet, work, "-", data=archive(name, binary))
        assert (work / name).read_bytes() == binary

    def source_archive(fmt, compression=""):
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w:" + compression, format=fmt) as out:
            src = tarfile.TarInfo("src/")
            src.type = tarfile.DIRTYPE
            src.mode = 0o555
            src.mtime = 42
            out.addfile(src)
            name = "src/" + "x" * 132
            item = tarfile.TarInfo(name)
            item.mode = 0o751
            item.mtime = 1000
            item.size = len(binary)
            out.addfile(item, io.BytesIO(binary))
            for path, kind, target in [
                ("src/sym", tarfile.SYMTYPE, "x" * 132),
                ("src/hard", tarfile.LNKTYPE, name),
            ]:
                info = tarfile.TarInfo(path)
                info.type, info.linkname = kind, target
                out.addfile(info)
        return buf.getvalue()

    for fmt in [tarfile.PAX_FORMAT, tarfile.GNU_FORMAT]:
        for compression in ["", "gz", "bz2", "xz"]:
            dest = root / f"dir-{fmt}-{compression}"
            dest.mkdir()
            data = source_archive(fmt, compression)
            extract(applet, dest, "-", "--mode=+w", "--warning=no-timestamp", data=data)
            folder = dest / "src"
            item = folder / ("x" * 132)
            assert item.read_bytes() == binary and item.stat().st_mtime == 1000
            assert stat.S_IMODE(item.stat().st_mode) == 0o751
            assert (folder / "sym").is_symlink() and (folder / "sym").resolve() == item
            assert (folder / "hard").samefile(item)
            assert folder.stat().st_mtime == 42
            folder.chmod(0o755)

    # Strip directory headers and hard-link sources, but keep relative symlink text.
    stripped = root / "stripped"
    stripped.mkdir()
    extract(applet, stripped, "-", "--strip-components=1", data=source_archive(tarfile.PAX_FORMAT))
    item = stripped / ("x" * 132)
    assert item.read_bytes() == binary and not (stripped / "src").exists()
    assert (stripped / "hard").samefile(item)
    assert os.readlink(stripped / "sym") == item.name

    # The original and final paths must both be safe. Stripping must never
    # replace a file, even if an ancestor is a symlink to an outside tree.
    for name in ["../escaped", "src/../escaped", "src/alias/escaped", "src/flat"]:
        extract(applet, work, "-", "--strip=1", data=archive(name), status=1)
    for rule in ["s,^src/,../,", "s,^src/,/,", "s,^src/,alias/,"]:
        extract(applet, work, "-", "--transform=" + rule, data=archive("src/escaped"), status=1)
    assert (work / "flat").read_bytes() == b"keep"
    assert not (outside / "escaped").exists() and not (work / "escaped").exists()
    assert not (root / "escaped").exists()

    # A stripped link loses a parent. A hard-link target must refer to the
    # selected original file, even if another file has the same stripped name.
    for kind, target in [(tarfile.SYMTYPE, "../outside"), (tarfile.LNKTYPE, "omit/item")]:
        dest = root / ("links-" + kind.decode())
        dest.mkdir()
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w") as out:
            out.addfile(tarfile.TarInfo("pkg/item"))
            out.addfile(tarfile.TarInfo("omit/item"))
            link = tarfile.TarInfo("pkg/link")
            link.type, link.linkname = kind, target
            out.addfile(link)
        extract(applet, dest, "-", "--strip=1", "--exclude=omit", data=buf.getvalue(), status=1)
        assert (dest / "item").is_file() and not os.path.lexists(dest / "link")

    # Dot aliases share a normalized archive name but can land at different
    # paths. Hard links must refer to the exact destination after stripping.
    dots = root / "dots"
    dots.mkdir()
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as out:
        for name, value in [("pkg/item", b"first"), ("./pkg/item", b"second")]:
            item = tarfile.TarInfo(name)
            item.size = len(value)
            out.addfile(item, io.BytesIO(value))
        link = tarfile.TarInfo("pkg/hard")
        link.type, link.linkname = tarfile.LNKTYPE, "pkg/item"
        out.addfile(link)
    extract(applet, dots, "-", "--strip=1", data=buf.getvalue())
    assert (dots / "hard").samefile(dots / "item")
    assert (dots / "hard").read_bytes() == b"first"
    assert (dots / "pkg/item").read_bytes() == b"second"

    # A top-level directory must not be a symlink or be traversed by a link.
    extract(applet, work, "-", "--one-top-level=alias", data=archive("escaped"), status=1)
    assert not (outside / "escaped").exists()
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as out:
        out.addfile(tarfile.TarInfo("out/item"))
        link = tarfile.TarInfo("bad")
        link.type, link.linkname = tarfile.SYMTYPE, "../out/item"
        out.addfile(link)
    extract(applet, work, "-", "--one-top-level=out", data=buf.getvalue(), status=1)
    assert (work / "out/item").exists() and not os.path.lexists(work / "out/bad")

    # File lists are data, never an alternative way to direct filesystem access.
    for contents in [b"-C ../outside\n", b"", b" \n"]:
        (work / "members").write_bytes(contents)
        extract(applet, work, "-", "-Tmembers", data=archive("escaped"), status=1)
        assert not (outside / "escaped").exists() and not (work / "escaped").exists()

    # Normalize descriptor lookups and hard-link sources, preserving symlink text.
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.PAX_FORMAT) as out:
        item = tarfile.TarInfo("./data//./é")
        item.size = len(binary)
        out.addfile(item, io.BytesIO(binary))
        for name, kind, target in [
            ("links/./hard", tarfile.LNKTYPE, "./data//é"),
            ("links//sym", tarfile.SYMTYPE, ".././data//é"),
        ]:
            link = tarfile.TarInfo(name)
            link.type, link.linkname = kind, target
            out.addfile(link)
    extract(applet, work, "-", data=buf.getvalue())
    assert (work / "links/hard").samefile(work / "data/é")
    assert os.readlink(work / "links/sym") == ".././data//é"
    assert (work / "links/sym").read_bytes() == binary

    # An embedded NUL in a PAX override must fail before any directory is created.
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.PAX_FORMAT) as out:
        item = tarfile.TarInfo("fallback")
        item.pax_headers = {"path": "unsafe/short\0suffix"}
        out.addfile(item)
    extract(applet, work, "-", data=buf.getvalue(), status=1)
    assert not (work / "unsafe").exists() and not (work / "fallback").exists()

    # No symlink or hard link can escape the archive directory.
    for link_type in [tarfile.SYMTYPE, tarfile.LNKTYPE]:
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w") as out:
            link = tarfile.TarInfo("bad")
            link.type, link.linkname = link_type, "../outside"
            out.addfile(link)
        extract(applet, work, "-", data=buf.getvalue(), status=1)
        assert not (work / "bad").is_symlink() and not (work / "bad").exists()

    # Compare logical archive contents, independent of tar header dialect.
    incoming = work / "source"
    incoming.mkdir()
    (incoming / "grub.cfg").write_bytes(binary)
    (incoming / "grub.cfg").chmod(0o744)
    for flags in ["-cf", "-czf", "-cjf", "-cJf", "cf"]:
        file = work / "created.tar"
        result = subprocess.run(
            [*applet, flags, file.name, "-C", "source", "--mtime=@500", "grub.cfg"],
            cwd=work, capture_output=True, timeout=10,
        )
        assert (result.returncode, result.stdout, result.stderr) == (0, b"", b""), result
        with tarfile.open(file, "r:*") as created:
            assert created.getnames() == ["grub.cfg"]
            member = created.getmember("grub.cfg")
            assert member.mode == 0o744 and member.mtime == 500
            assert created.extractfile(member).read() == binary

    # Compare natively emitted archives to GNU tar by decoded names and metadata
    # instead of comparing padding, compression timestamps or implementation IDs.
    (incoming / "pkg").mkdir()
    (incoming / "pkg" / "script").write_bytes(b"#!/bin/sh\n")
    for n, args in enumerate([
        ["cJf", "result", "--owner=0", "--group=0", "--mtime=1970-01-01 00:00:00 UTC",
         r"--transform=s!^\.!release!", "."],
        ["-zcf", "result", "--mtime=@1", "--sort=name", "--transform", "s/pkg/new/", "./pkg/"],
        ["-cf", "result", "--transform", "s,^,bundle/,", "grub.cfg", "pkg"],
        ["cf", "result", "--sort=name", "--mtime=@1", "--owner=0", "--group=0",
         "--numeric-owner", "pkg/"],
        ["-cf", "result", "--wildcards", "grub.cfg", "pkg/script"],
        ["--create", "--verbose", "--file=result", "pkg"],
    ]):
        snapshots = []
        for idx, command in enumerate([["tar"], applet]):
            # Keep output outside the source tree for an archive of ".".
            target = root / f"archive-{n}-{idx}"
            argv = [arg.replace("result", str(target)) for arg in args]
            proc = subprocess.run([*command, *argv], cwd=incoming, capture_output=True, timeout=10)
            assert proc.returncode == 0, proc
            with tarfile.open(target, "r:*") as created:
                snapshots.append(sorted(
                    (entry.name, entry.type, entry.mode, entry.uid, entry.gid, entry.mtime,
                     created.extractfile(entry).read() if entry.isfile() else None)
                    for entry in created
                ))
        assert snapshots[0] == snapshots[1], (args, snapshots)

    for replacement in ["../", "/"]:
        invalid = subprocess.run(
            [*applet, "-cf", "-", "--transform", f"s!^!{replacement}!", "grub.cfg"],
            cwd=incoming, capture_output=True, timeout=10,
        )
        assert invalid.returncode != 0 and invalid.stderr and not invalid.stdout, invalid
