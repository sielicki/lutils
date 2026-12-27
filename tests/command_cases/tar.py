# SPDX-License-Identifier: Apache-2.0
"""GNU tar comparisons include member selection and the complete extracted tree."""

from io import BytesIO
import tarfile

from corpus import Case


def archive(child_first=False):
    data = BytesIO()
    with tarfile.open(fileobj=data, mode="w", format=tarfile.USTAR_FORMAT) as out:
        folder = tarfile.TarInfo("pkg/")
        folder.type = tarfile.DIRTYPE
        folder.mode = 0o750
        folder.mtime = 42
        if not child_first:
            out.addfile(folder)
        for name, content in [
            ("pkg/item", b"abc\0\xff"),
            ("pkg/skip.log", b"skip\n"),
            ("pkg/sub/other", b"other\n"),
            ("single", b"single\n"),
        ]:
            item = tarfile.TarInfo(name)
            item.size = len(content)
            item.mode = 0o666
            item.mtime = 123
            item.uid = item.gid = 4242
            out.addfile(item, BytesIO(content))
        if child_first:
            out.addfile(folder)
    return data.getvalue()


TAR = ("a.tar", archive())


def case(name, args, files=(), **kwargs):
    return Case("behavior", "tar", name, args, reference="tar", files=(TAR, *files), **kwargs)


CASES = [
    case("strip-components", ("-xf", "a.tar", "--strip-components=1"), check_mtimes=("item",)),
    case("strip-original-name", ("-xf", "a.tar", "--strip=1", "pkg/sub/other")),
    case("exclude-glob", ("-xf", "a.tar", "--exclude=*.log")),
    case("exclude-parent", ("-tf", "a.tar", "--exclude", "sub")),
    case("exclude-file", ("-tf", "a.tar", "--exclude-from=ignore"),
         files=(("ignore", b"*.log\nsingle"),)),
    case("unanchored", ("-xf", "a.tar", "--no-anchored", "--exclude=skip.log")),
    case("anchored", ("-tf", "a.tar", "--anchored", "--exclude=skip.log")),
    case("members-file", ("-tf", "a.tar", "-T", "members"),
         files=(("members", b"pkg/sub/other\npkg/item\n"),)),
    case("members-empty-listing", ("-tf", "a.tar", "-Tempty"), files=(("empty", b""),)),
    case("members-stdin", ("-xf", "a.tar", "-T-", "--strip-components", "1"),
         stdin=b"pkg/item\n"),
    case("member-list-and-operand", ("-tf", "a.tar", "--files-from=members", "single"),
         files=(("members", b"pkg/item\n"),)),
    case("wildcard-list", ("-tf", "a.tar", "--wildcards", "*.log")),
    case("wildcard-children", ("-tf", "a.tar", "--wildcards", "pkg/*")),
    case("wildcard-extract", ("-xf", "a.tar", "--wildcards", "pkg/*")),
    case("directory-only", ("-tf", "a.tar", "--no-recursion", "pkg")),
    case("same-permissions", ("-xf", "a.tar", "--same-permissions"),
         check_mtimes=("pkg", "pkg/item")),
    case("child-first-directory", ("-xpf", "late.tar"),
         files=(("late.tar", archive(child_first=True)),), check_mtimes=("pkg", "pkg/item")),
    case("preserve-mode", ("-xpf", "a.tar", "pkg/item")),
    case("restore-mask", ("-xpf", "a.tar", "--no-same-permissions")),
    case("touch", ("-xf", "a.tar", "--touch")),
    case("touch-and-mode", ("xmpf", "a.tar")),
    case("owner-and-mode", ("-xf", "a.tar", "--no-same-owner", "--no-same-permissions")),
    case("directory-restore", ("-xf", "a.tar", "--delay-directory-restore"),
         check_mtimes=("pkg", "pkg/item")),
    case("existing-directory", ("-xf", "a.tar", "--no-overwrite-dir"),
         dirs=("pkg",), modes=(("pkg", 0o700),)),
    case("top-directory", ("-xf", "a.tar", "--one-top-level=out")),
    case("stdout-filter", ("-xOf", "a.tar", "--strip=1", "--exclude=*.log")),
    case("rename-extraction", ("-xf", "a.tar", "--transform=s/^pkg/root/")),
    case("display-destination", ("-xvf", "a.tar", "--strip=1",
                                 "--show-transformed-names", "pkg/item")),
]
