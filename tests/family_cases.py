# SPDX-License-Identifier: Apache-2.0
"""Behavioral cases for utility families beyond the initial coreutils matrix.

Each case has a controlled input or filesystem effect. References are selected
explicitly to distinguish commands with overlapping names.
Privileged and interactive commands need a separate isolated test setup.
"""

import io
import tarfile

from corpus import Case


def _archive() -> bytes:
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w") as archive:
        item = tarfile.TarInfo("hello.txt")
        item.size = 6
        item.mode = 0o640
        item.mtime = 0
        archive.addfile(item, io.BytesIO(b"hello\n"))
    return buffer.getvalue()


def family_cases() -> list[Case]:
    out: list[Case] = []

    def add(util: str, name: str, args=(), *, reference="gnu", stdin=b"",
            files=(), dirs=(), links=(), min_runtime=None, max_runtime=None):
        out.append(Case("behavior", util, name, args=tuple(args), stdin=stdin,
                        files=tuple(files), dirs=tuple(dirs), links=tuple(links),
                        reference=reference, min_runtime=min_runtime,
                        max_runtime=max_runtime))

    # Find: selection, traversal limits, symlink policy, binary-safe output,
    # and a mutating action whose result is checked by the filesystem snapshot.
    tree = (("a.txt", b"alpha\n"), ("b.tmp", b"remove\n"),
            ("sub/c.txt", b"gamma\n"), ("sub/d.tmp", b"remove\n"))
    add("find", "name-and-type", [".", "-type", "f", "-name", "a.txt"],
        files=tree, dirs=["sub"])
    add("find", "max-depth", [".", "-maxdepth", "1", "-type", "f",
                              "-name", "*.txt"],
        files=tree, dirs=["sub"])
    add("find", "empty-directory", [".", "-type", "d", "-empty"],
        dirs=["empty", "nonempty"], files=[("nonempty/child", b"x")])
    add("find", "print-null", [".", "-name", "a.txt", "-print0"], files=tree)
    add("find", "follow-symlink", ["-L", ".", "-type", "f", "-name", "alias"],
        files=[("a.txt", b"x")], links=[("alias", "a.txt")])
    add("find", "delete-matches", [".", "-name", "*.tmp", "-delete"],
        files=tree, dirs=["sub"])
    add("find", "bootstrap-shared-library", ["libs/", "-name", "*.so*", "-exec",
        "printf", "<%s>\\n", "{}", ";"],
        files=[("libs/a b.so.1", b""), ("libs/ignored.a", b"")])
    add("find", "trailing-slash-path", ["sub/", "-path", "sub/c.txt",
        "-printf", r"%H\0%p\0%P\0"], files=tree)
    add("find", "exec-test-short-circuit", [".", "-type", "f", "-exec", "test",
        "-s", "{}", ";", "-exec", "printf", "[%s]", "{}", ";"],
        files=[("nonempty", b"x"), ("empty", b"")])
    add("find", "exec-plus-multiple-roots", ["a.txt", "sub/c.txt", "-exec",
        "printf", "%s and %s\\n", "{}", "+"], files=tree)
    add("find", "exec-plus-failure", ["a.txt", "-exec", "false", "{}", "+"], files=tree)
    add("find", "prune-or", [".", "-name", "sub", "-prune", "-o", "-type",
        "f", "-iname", "*.[Tt]XT", "-print0"], files=tree)
    add("find", "cargo-regex", [".", "-type", "f", "!", "(", "-regex",
        r".*\.\(so.[0-9.]+\|so\|a\|dylib\)", ")", "-print0"],
        files=[("tool", b""), ("tool.so.1", b""), ("tool.a", b"")])
    add("find", "relative-links", ["sub", "-type", "l", "-printf", r"%H\0%p\0%P\0"],
        files=tree, links=[("sub/link", "../a.txt")])
    add("find", "delete-broken-symlink", [".", "-xtype", "l", "-delete"],
        files=tree, links=[("good", "a.txt"), ("broken", "missing")])
    add("find", "delete-bottom-up", ["sub", "-delete"], files=tree)
    add("find", "follow-root-only", ["-H", "alias", "-type", "f", "-iname", "*.ppd",
        "-print0"], files=[("tree/printer.PPD", b"x"), ("elsewhere/other.ppd", b"")],
        links=[("alias", "tree"), ("tree/extra", "../elsewhere")])
    add("find", "delete-external-links", ["vendor", "-type", "l", "-lname",
        "/private/var/tmp/*", "-delete"],
        links=[("vendor/tmp", "/private/var/tmp/package"), ("vendor/keep", "../src")])
    add("find", "ignore-case-link", [".", "-ilname", "*/external/*"],
        links=[("ref", "../External/package")])
    add("find", "nonzero", [".", "-iname", "*.exe", "!", "-size", "0", "-print0"],
        files=[("tool.exe", b"x"), ("empty.exe", b"")])
    add("find", "rounded-size", [".", "-type", "f", "-size", "+1k", "-size", "-2M"],
        files=[("first", b"x" * 1024), ("second", b"y" * 1025)])

    # Xargs: token grouping, NUL separators, replacement, and empty input.
    add("xargs", "groups-of-two", ["-n", "2", "printf", "<%s,%s>\\n"],
        stdin=b"a b c d\n")
    add("xargs", "null-separated", ["-0", "-n", "1", "printf", "[%s]\\n"],
        stdin=b"a b\0c\0")
    add("xargs", "replacement", ["-I", "{}", "printf", "<%s>\\n", "{}"],
        stdin=b"first item\nsecond\n")
    add("xargs", "no-run-if-empty", ["-r", "printf", "unexpected"], stdin=b"")
    add("xargs", "strip-hook", ["-r", "-0", "-n1", "-P", "2", "--", "touch"],
        stdin=b"lib a.so\0lib\nb.so\0")
    add("xargs", "relative-link-hook", ["-0rn2", "-P2", "sh", "-c",
        'printf "%s" "$2" > "$1"', "sh"], stdin=b"one\0one file\0two\0two files\0")
    add("xargs", "attached-replacement", ["-0", "-I@", "printf", "<@>\\n"],
        stdin=b"a b\0c\nd\0")
    add("xargs", "long-options", ["--max-procs=1", "--replace={}", "printf", "[{}]"],
        stdin=b"first item\nsecond\n")
    add("xargs", "parallel-failure", ["-P2", "-n1", "test", "-z"],
        stdin=b"first second")
    add("xargs", "cluster-empty", ["-0r", "-n", "64", "-P", "2", "touch", "ran"])

    left = (("left", b"one\ntwo\nthree\n"),
            ("right", b"one\nTWO\nthree\n"))
    add("diff", "unified-change", ["-u", "--label", "left", "--label", "right",
                                   "left", "right"], files=left)
    add("diff", "ignore-space-change", ["-b", "left", "right"],
        files=[("left", b"a b\n"), ("right", b"a  b\n")])
    add("diff", "identical-files", ["-q", "left", "right"],
        files=[("left", b"same\n"), ("right", b"same\n")])
    add("cmp", "first-difference", ["left", "right"], files=left)
    add("cmp", "silent-equal-prefix", ["-s", "-n", "3", "left", "right"],
        files=left)
    add("comm", "common-only", ["-12", "left", "right"],
        files=[("left", b"a\nb\nd\n"), ("right", b"b\nc\nd\n")])
    add("comm", "left-only", ["-23", "left", "right"],
        files=[("left", b"a\nb\nd\n"), ("right", b"b\nc\nd\n")])
    add("diff3", "nonconflicting-merge", ["-m", "left", "base", "right"],
        files=[("left", b"ONE\na\nb\nc\nd\ne\nlast\n"),
               ("base", b"one\na\nb\nc\nd\ne\nlast\n"),
               ("right", b"one\na\nb\nc\nd\ne\nLAST\n")])
    add("diff3", "conflicting-merge", ["-m", "left", "base", "right"],
        files=[("left", b"ONE\n"), ("base", b"one\n"),
               ("right", b"UNO\n")])
    add("sdiff", "side-by-side-width", ["--width=30", "left", "right"],
        files=left)

    # Sed: addresses, extended patterns, multiple expressions, and in-place
    # editing. The latter checks the resulting file, not just command status.
    add("sed", "address-range", ["-n", "2,3p"], stdin=b"a\nb\nc\nd\n")
    add("sed", "capture-groups", ["-E", "s/([a-z]+):([0-9]+)/\\2=\\1/g"],
        stdin=b"a:1 b:22\n")
    add("sed", "multiple-expressions", ["-e", "1d", "-e", "s/a/A/g"],
        stdin=b"first\nalpha\nbeta\n")
    add("sed", "in-place-edit", ["-i", "s/red/blue/g", "input"],
        files=[("input", b"red\ngreen red\n")])
    add("sed", "libtool-search-path", ["-i", "ltmain.sh", "-e",
        r"s^eval \(sys_lib_search_path=\).*^\1'/lib'^",
        "-e", "s^eval sys_lib_.+search_path=.*^^"],
        files=[("ltmain.sh", b"eval sys_lib_search_path=/usr/lib\nkeep\n")])
    add("sed", "pkgconfig-includedir", ["-i", "/^includedir=/s,=${prefix},=/dev,", "foo.pc"],
        files=[("foo.pc", b"includedir=${prefix}/include\nlibdir=${prefix}/lib\n")])
    add("sed", "per-file-shebang", ["-i.orig", r"1 s|.*|#\!/bin/sh|", "a", "b"],
        files=[("a", b"#!/usr/bin/env sh\na\n"), ("b", b"#!/bin/bash\nb")])
    add("sed", "escaped-delimiters", [r"s/\/bin\/sh/\/usr\/bin\/sh; echo ok/; /skip/d"],
        stdin=b"#!/bin/sh\nskip\n")
    add("sed", "replace-link", ["--in-place", r"s/old/new/g", "link"],
        files=[("src", b"old\n")], links=[("link", "src")])
    add("sed", "extended-in-place", ["-Ei", r"s/^(.+):([0-9]+)$/\2=\1/", "file"],
        files=[("file", b"port:80\n")])
    add("sed", "inject-headers", ["-i", "-e", "1i #include <cstdint>",
        "-e", "/allheaders.h/a#include \"pix_internal.h\"", "source.cc"],
        files=[("source.cc", b'#include "allheaders.h"\nint main() {}\n')])
    add("sed", "append-to-last", ["$ a import sys; sys.exit(0)"], stdin=b"a\nb")
    add("sed", "replace-range", [r"/^start/,/^end/c\set(VERSION 2)"],
        stdin=b"before\nstart\nignored\nend\nafter\nstart\nend\n")
    add("sed", "delete-hook-block", ["-i", "/^hooks:/,+2 d", "a", "b"],
        files=[("a", b"version: 1\nhooks:\n  a\n"), ("b", b"version: 2\nhooks:\n  b\n  c\nend\n")])
    add("sed", "delete-until-end", ["/^#Preview/,$d"], stdin=b"keep\n#Preview {\n}\n")
    add("sed", "replace-first-only", ["0,/old/s/old/new/"], stdin=b"old\nold\n")
    add("sed", "defer-appends", ["-e", "1a after", "-e", "1d"], stdin=b"remove\nkeep\n")
    add("sed", "update-first-hash", ["-i", '0,/hash = "[^"]*"/{s||hash = "new"|}', "pkg.nix"],
        files=[("pkg.nix", b'name = "example";\nhash = "one";\nhash = "two";\n')])
    add("sed", "platform-range", [r'/linux\.AppImage/,/hash/{s|hash = ".*"|hash = "new"|}'],
        stdin=b'linux.AppImage\nhash = "linux"\nmac.dmg\nhash = "mac"\n')
    add("sed", "nested-commands", ["-e", "/enabled/{", "-e", "s/old/new/g; /new/{p;d}", "-e", "}"],
        stdin=b"enabled old\nold\nenabled alone\n")
    add("sed", "skip-regex", ["/keep/!{ /other/d; s/a/b/ };s//saved/"],
        stdin=b"keep\nother\na\n")
    add("sed", "unterminated-last-line", ["s/o/O/g"], stdin=b"foo")

    # Tar: compare listing, extraction to stdout, and the resulting file tree.
    archive = (("archive.tar", _archive()),)
    add("tar", "list-archive", ["-tf", "archive.tar"],
        reference="tar", files=archive)
    add("tar", "extract-to-stdout", ["-xOf", "archive.tar", "hello.txt"],
        reference="tar", files=archive)
    add("tar", "extract-files", ["-xf", "archive.tar"],
        reference="tar", files=archive)

    src = io.BytesIO()
    with tarfile.open(fileobj=src, mode="w", format=tarfile.USTAR_FORMAT) as stream:
        folder = tarfile.TarInfo("source/")
        folder.type = tarfile.DIRTYPE
        folder.mode = 0o755
        stream.addfile(folder)
        script = tarfile.TarInfo("source/configure")
        script.mode = 0o755
        script.size = 10
        stream.addfile(script, io.BytesIO(b"#!/bin/sh\n"))
    add("tar", "stdenv-unpack", ["xf", "-", "--mode=+w", "--warning=no-timestamp"],
        stdin=src.getvalue(), reference="tar")
    add("tar", "unpack-subtree", ["-C", "build", "-xf", "src.tar", "source"],
        files=[("src.tar", src.getvalue())], dirs=["build"], reference="tar")

    # These are read-only or local, unprivileged behaviors from other families.
    add("getfacl", "concise-permissions", ["-cp", "input"],
        reference="acl", files=[("input", b"data")])
    add("setfacl", "change-mode-bits", ["-m", "u::rwx,g::---,o::---", "input"],
        reference="acl", files=[("input", b"data")])
    add("setfacl", "named-user-acl", ["-m", "u:12345:r--", "input"],
        reference="acl", files=[("input", b"data")])
    add("cal", "leap-february", ["2", "2000"], reference="util-linux")
    add("hexdump", "canonical-binary", ["-C"], reference="util-linux",
        stdin=b"a\x00b\xff\n")
    add("rev", "multiple-lines", reference="util-linux", stdin=b"abc\n12\n")
    add("mountpoint", "ordinary-directory", ["-q", "ordinary"],
        reference="util-linux", dirs=["ordinary"])
    add("hostname", "current-name", reference="hostname")
    add("sysctl", "kernel-name", ["-n", "kernel.ostype"], reference="procps")
    add("sleep", "minimum-duration", ["0.5"], min_runtime=0.4)
    add("timeout", "pass-through", ["1", "sh", "-c", "printf ok"])
    add("timeout", "deadline", ["0.2", "sh", "-c",
                                "printf start; sleep 1; printf end"],
        min_runtime=0.1, max_runtime=0.6)
    return out
