# SPDX-License-Identifier: Apache-2.0
"""Reference checks for installing new files and creating directory trees."""

from command_cases import coreutils
from corpus import Case


CASES = [
    Case("gnu", "install", "emacsql-mode", ("-m=755", "-D", "source", "bin/tool"),
         files=(("source", b"sql"),)),
    Case("gnu", "install", "strip-program",
         ("-Dsm755", "--strip-program=./strip-fixture", "src", "bin/tool"),
         files=(("src", b"before"), ("strip-fixture", b'#!/bin/sh\nprintf after > "$1"\n')),
         modes=(("strip-fixture", 0o755),)),
    Case("gnu", "install", "bootstrap-yacc", ("-Dm", "444", "liby.a", "out/lib/liby.a"),
         files=(("liby.a", b"lib"),)),
    Case("gnu", "install", "desktop-hook", ("-D", "-m", "444", "-t", "share/apps", "a", "b"),
         files=(("a", b"a"), ("b", b"b"))),
    Case("gnu", "install", "alacritty", ("-D", "a.desktop", "-t", "out/apps"),
         files=(("a.desktop", b"data"),)),
    Case("gnu", "install", "manual", ("-dm750", "out/share/man/man1", "out/share/man/man5")),
    Case("gnu", "install", "preserve-mtime", ("-Dpm644", "input", "lib/file"),
         files=(("input", b"data"),), mtimes_ns=(("input", 1234567890123456789),),
         check_mtimes=("lib/file",)),
    Case("gnu", "install", "long-options",
         ("--mode=u=rw,g=r", "--target-directory=bin", "a"), files=(("a", b"x"),),
         dirs=("bin",)),
    *coreutils("install", "empty-renamed", ("src/empty", "bin/tool"),
               files=(("src/empty", b""),), dirs=("bin",)),
    *coreutils("install", "copy-buffer-tail", ("payload", "copy"),
               files=(("payload", bytes(range(256)) * 256 + b"\xff"),)),
    *coreutils("install", "hidden-basename", ("src/.café data", "share/"),
               files=(("src/.café data", b"contents\n"), ("share/keep", b"unchanged"))),
    *coreutils("install", "dash-basename", ("./src/-d", "."),
               files=(("src/-d", b"file\n"),)),
    *coreutils("install", "source-symlink", ("alias", "bin"),
               files=(("src/tool", b"target\n"),), links=(("alias", "src/tool"),),
               dirs=("bin",)),
    *coreutils("install", "directory-symlink", ("src/tool", "bin"),
               files=(("src/tool", b"data"),), dirs=("stage/bin",),
               links=(("bin", "stage/bin"),)),
    *coreutils("install", "shared-parents", ("-d", "tree/lib/pkg", "tree/lib/doc", "tree/bin")),
    *coreutils("install", "repeat-directories", ("-d", "stage", "stage/bin", "stage/bin"),
               files=(("stage/keep", b"unchanged"),)),
    *coreutils("install", "directory-components", ("-d", "./-stage//./data files/")),
]
