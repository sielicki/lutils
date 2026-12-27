# SPDX-License-Identifier: Apache-2.0
"""Synthetic nixpkgs hook inputs shared by GNU and the standalone applets."""

import io
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

from reference import reference_command, snapshot


STAMP = 1_000_000_000_123_456_789


def exercise(root: Path, binaries: Path | None):
    def exe(name):
        if binaries is not None:
            return str(binaries / name)
        return reference_command("tar" if name == "tar" else "gnu", name)[0]

    def run(name, *args, data=b""):
        cmd = [exe(name), *args]
        p = subprocess.run(cmd, input=data, cwd=root, capture_output=True, timeout=10,
                           env={**os.environ, "LC_ALL": "C", "TZ": "UTC", "TMPDIR": str(root)})
        if p.returncode or p.stderr:
            raise AssertionError((cmd, p.returncode, p.stdout, p.stderr))
        return p.stdout

    # Directory unpack deliberately breaks aliases introduced by store optimization.
    # Archive copies for rewrapping binutils must keep those same aliases.
    (root / "store/bin").mkdir(parents=True)
    tool = root / "store/bin/tool"
    tool.write_bytes(b"#!/usr/bin/env sh\necho tool\n")
    tool.chmod(0o555)
    os.utime(tool, ns=(STAMP, STAMP))
    (root / "store/bin/tool-alias").hardlink_to(tool)
    (root / "store/bin/missing").symlink_to("../absent")
    run("cp", "-r", "--preserve=timestamps", "--reflink=auto", "--", "store", "src")
    run("cp", "-a", "store", "archive")
    for tree in ("src", "archive"):
        copy = root / tree / "bin/tool"
        assert copy.stat().st_mtime_ns == STAMP and os.access(copy, os.X_OK)
        assert copy.samefile(copy.with_name("tool-alias")) == (tree == "archive")
        assert not copy.samefile(tool)
        assert os.readlink(copy.with_name("missing")) == "../absent"
    run("chmod", "-R", "u+w", "--", "src")
    run("chmod", "+x", "--", "src")

    # Preserve the script's timestamp across a shebang rewrite and installation.
    script = "src/bin/tool"
    stamp = run("stat", "--printf", "%y", script).decode()
    temp = Path(os.fsdecode(run("mktemp", "-t", "patchShebangs.XXXXXXXXXX").rstrip(b"\n")))
    assert temp.parent == root and temp.is_file()
    temp.write_bytes(run("sed", "-e", r"1 s|.*|#\!/bin/sh|", script))
    (root / script).write_bytes(temp.read_bytes())
    temp.unlink()
    run("touch", "--date", stamp, script)
    run("install", "-Dpm755", script, "out/bin/tool")
    installed = root / "out/bin/tool"
    assert installed.read_bytes() == b"#!/bin/sh\necho tool\n"
    assert installed.stat().st_mtime_ns == STAMP
    run("ln", "-s", "/stale", "out/bin/alias")
    run("ln", "-snrf", str(installed), "out/bin/alias")
    assert os.readlink(installed.with_name("alias")) == "tool"

    # Cargo discovers executables after copying the release tree.
    (root / "release").mkdir()
    for name, mode in (("tool", 0o755), ("libtool.so.2", 0o755), ("info", 0o644)):
        path = root / "release" / name
        path.write_bytes(b"data")
        path.chmod(mode)
    run("cp", "-r", "release", "release-tmp")
    programs = run("find", "release-tmp", "-maxdepth", "1", "-type", "f", "-executable",
                   "!", "(", "-regex", r".*\.\(so.[0-9.]+\|so\|a\|dylib\)", ")")
    assert programs == b"release-tmp/tool\n", programs
    (root / "bins").mkdir()
    run("xargs", "-r", exe("cp"), "-t", "bins", data=programs)
    assert os.access(root / "bins/tool", os.X_OK)

    # Go's getGoDirs discovers packages twice, for all sources and for tests.
    # Check every pipeline stage so a failed find cannot look like an empty build.
    for name in ("main.go", "cmd/tool/a.go", "cmd/tool/b.go", "cmd/tool/a_test.go",
                 "vendor/dep/dep_test.go", "skip/skip_test.go", "docs/notes"):
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()
    for glob, expected in (("*.go", b".\n./cmd/tool\n"), ("*test.go", b"./cmd/tool\n")):
        dirs = run("find", ".", "-type", "f", "-name", glob,
                   "-exec", exe("dirname"), "{}", ";")
        local = run("grep", "-v", "/vendor/", data=dirs)
        unique = run("sort", "--unique", data=local)
        packages = run("grep", "-v", "/skip$", data=unique)
        assert packages == expected, (glob, dirs, packages)

    # Record actual matches even when the calling shell would ignore failure.
    (root / "lib/debug").mkdir(parents=True)
    (root / "lib/debug/ignored.a").write_bytes(b"")
    library = root / "lib/a, b.so.1"
    library.write_bytes(b"fake")
    (root / "lib/alias.so").hardlink_to(library)
    names = run("find", "lib/", "-name", "*.so*", "-exec",
                exe("printf"), r"%s\0", "{}", ";")
    assert sorted(names.split(b"\0")) == [b"", b"lib/a, b.so.1", b"lib/alias.so"], names

    # The strip hook must start one worker per inode even with commas and spaces.
    entries = run("find", "lib", "-type", "f", "-a", "!", "-path", "lib/debug/*",
                  "-printf", r"%D-%i,%p\0")
    unique = run("sort", "-t,", "-k1,1", "-u", "-z", data=entries)
    paths = run("cut", "-d,", "-f2-", "-z", data=unique)
    actions = run("xargs", "-r", "-0", "-n1", "-P", "2", "--",
                  exe("printf"), r"%s\0", data=paths)
    assert actions in (b"lib/a, b.so.1\0", b"lib/alias.so\0"), actions

    # Simulate a pre-decompressed source archive from the generic unpack hook.
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.USTAR_FORMAT) as archive:
        info = tarfile.TarInfo("pkg/configure")
        info.mode, info.mtime, info.size = 0o555, STAMP // 10**9, 3
        archive.addfile(info, io.BytesIO(b"ok\n"))
    run("tar", "xf", "-", "--mode=+w", "--warning=no-timestamp", data=buf.getvalue())
    configure = root / "pkg/configure"
    assert configure.read_bytes() == b"ok\n" and os.access(configure, os.X_OK)
    extracted_mode = configure.stat().st_mode
    run("chmod", "-R", "u+w", "--", "pkg")
    assert os.access(configure, os.W_OK)
    tree = snapshot(root, ("src/bin/tool", "archive/bin/tool", "out/bin/tool", "pkg/configure"))
    return (*tree, ("<tar initial mode>", extracted_mode))


def main():
    binaries = Path(sys.argv[1]).absolute().parent
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        expected = exercise(root, None)
    with tempfile.TemporaryDirectory() as temp:
        actual = exercise(Path(temp), binaries)
    if expected != actual:
        a = {row[0]: row[1:] for row in expected}
        b = {row[0]: row[1:] for row in actual}
        raise AssertionError({name: (a.get(name), b.get(name))
                              for name in a.keys() | b.keys() if a.get(name) != b.get(name)})
    print("nixpkgs hook fixtures match GNU")


if __name__ == "__main__":
    main()
