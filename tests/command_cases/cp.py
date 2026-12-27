# SPDX-License-Identifier: Apache-2.0
"""Copy contracts from package installation hooks."""

from command_cases import coreutils
from corpus import Case

CASES = [
    *coreutils("cp", "short-final-read", ("src", "dst"),
               files=(("src", bytes(range(256)) * 256 + b"\x00"),)),
    *coreutils("cp", "target-dir-many", ("-t", "bin", "build/a", "build/b"),
               files=(("build/a", b"a"), ("build/b", b"b")), dirs=("bin",)),
    *coreutils("cp", "target-after-source", ("tool", "--target-directory=bin"),
               files=(("tool", b"tool"),), dirs=("bin",)),
    *coreutils("cp", "exact-tree", ("-RT", "tree", "dest"),
               files=(("tree/tool", b"x"), ("dest/keep", b"k"))),
    Case("gnu", "cp", "cargo-dsym", ("-RLt", "bin/", "tool.dSYM"),
         files=(("debug/symbols", b"dwarf"),), dirs=("bin",),
         links=(("tool.dSYM", "debug"),)),
    Case("gnu", "cp", "attached-target", ("-t-dest", "--", "-source"),
         files=(("-source", b"data"),), dirs=("-dest",)),
]

STAMP = 1_234_567_890_123_456_789

# Compare aliases within the destination and separately from the source.
# The generic unpacker must split store-optimized hard links. Archive mode
# needs to preserve the same links when copying a previous toolchain.
TREE = dict(
    files=(("src/bin/tool", b"#!/bin/sh\n"), ("src/data", b"data")),
    hardlinks=(("src/bin/alias", "src/bin/tool"),),
    links=(("src/dangling", "./absent"),),
    modes=(("src/bin/tool", 0o751), ("src/data", 0o600), ("src/bin", 0o750)),
    mtimes_ns=(("src", STAMP), ("src/bin", STAMP + 1), ("src/bin/tool", STAMP + 2),
               ("src/dangling", STAMP + 3)),
    check_mtimes=("out", "out/bin", "out/bin/tool", "out/bin/alias", "out/dangling"),
)

CASES += [
    Case("gnu", "cp", "unpack-store-tree",
         ("-r", "--preserve=timestamps", "--reflink=auto", "--", "src", "out"), **TREE),
    Case("gnu", "cp", "binutils-archive", ("-a", "src", "out"), **TREE),
    Case("gnu", "cp", "independent-archive",
         ("--archive", "--no-preserve=links", "src", "out"), **TREE),
    *coreutils("cp", "cargo-executable", ("-r", "release", "staged"),
               files=(("release/bin", b"program"),), modes=(("release/bin", 0o755),)),
    Case("gnu", "cp", "hard-link-operands", ("-d", "-t", "bin", "a", "b", "c"),
         files=(("a", b"tool"),), hardlinks=(("b", "a"),),
         links=(("c", "a"),), dirs=("bin",)),
    Case("gnu", "cp", "preserve-overwrite", ("-p", "src", "dst"),
         files=(("src", b"new"), ("dst", b"previous")), modes=(("src", 0o770),),
         mtimes_ns=(("src", STAMP),), check_mtimes=("dst",)),
    Case("gnu", "cp", "times-only-overwrite", ("--preserve=timestamps", "src", "dst"),
         files=(("src", b"new"), ("dst", b"previous")), modes=(("src", 0o755), ("dst", 0o600)),
         mtimes_ns=(("src", STAMP),), check_mtimes=("dst",)),
]

CASES += [
    # PostgreSQL extensions rearrange staged files via source hard links.
    Case("gnu", "cp", "extension-hard-links", ("-alt", "out", "stage/bin", "stage/lib"),
         files=(("stage/bin/tool", b"tool"), ("stage/lib/module", b"module")),
         modes=(("stage/bin/tool", 0o751),), dirs=("out",)),
    # BEAM follows a top-level release link but keeps links inside the tree.
    Case("gnu", "cp", "follow-operand", ("-Hrt", "out", "release"),
         files=(("build/data", b"content"),), dirs=("out",),
         links=(("release", "build"), ("build/alias", "data"), ("build/missing", "absent"))),
    # New files from the Nix store should be writable and lose execute bits.
    Case("gnu", "cp", "reset-source-mode", ("-rT", "--no-preserve=mode", "src", "out"),
         files=(("src/bin/tool", b"tool"),), modes=(("src/bin/tool", 0o555), ("src/bin", 0o700))),
    Case("gnu", "cp", "reset-archive", ("-a", "--no-preserve=all", "src", "out"),
         files=(("src/file", b"contents"),), hardlinks=(("src/alias", "src/file"),),
         modes=(("src/file", 0o444),)),
]

CASES += [
    Case("gnu", "cp", "verbose-beam-release", ("-vHrt", "out", "release"),
         dirs=("out",), files=(("build/beam", b"executable"),),
         links=(("release", "build"),)),
    Case("gnu", "cp", "verbose-archive",
         ("--archive", "--verbose", "--target-directory=out", "input", "alias"),
         files=(("input", b"payload"),), dirs=("out",), links=(("alias", "input"),)),
    Case("gnu", "cp", "verbose-merge", ("-vRT", "src", "dest"),
         files=(("src/new", b"one"), ("dest/old", b"two"))),
    Case("gnu", "cp", "verbose-update-skip", ("-vu", "src", "dst"),
         files=(("src", b"source"), ("dst", b"current")),
         mtimes_ns=(("src", STAMP), ("dst", STAMP + 1_000_000_000))),
]

# The focused xattr script also compares raw names and values, which are
# outside the generic corpus snapshot.
CASES += [
    Case("gnu", "cp", "preserve-xattr-overwrite", ("--preserve=xattr", "src", "dst"),
         files=(("src", b"replacement"), ("dst", b"old")), modes=(("src", 0o755), ("dst", 0o600))),
    Case("gnu", "cp", "preserve-mode-xattr", ("--preserve=mode,xattr", "src", "dst"),
         files=(("src", b"script"),), modes=(("src", 0o551),)),
    Case("gnu", "cp", "archive-no-xattr", ("-a", "--no-preserve=xattr", "src", "out"), **TREE),
]

PAIR = (("src", b"replacement"), ("dst", b"old"))
ALIASES = (("other", "dst"),)
CASES += [
    Case("gnu", "cp", "force-writable-link", ("-f", "src", "dst"),
         files=PAIR, hardlinks=ALIASES),
    Case("gnu", "cp", "force-read-only-link", ("--force", "src", "dst"),
         files=PAIR, hardlinks=ALIASES, modes=(("dst", 0o444),)),
    Case("gnu", "cp", "remove-breaks-link", ("--remove-destination", "src", "dst"),
         files=PAIR, hardlinks=ALIASES),
    Case("gnu", "cp", "remove-source-alias", ("--remove-destination", "src", "dst"),
         files=(PAIR[0],), hardlinks=(("dst", "src"),)),
    Case("gnu", "cp", "remove-target-link", ("--remove-destination", "src", "link"),
         files=PAIR, links=(("link", "dst"),)),
    Case("gnu", "cp", "backup-simple", ("-b", "src", "dst"), files=PAIR, hardlinks=ALIASES),
    Case("gnu", "cp", "backup-suffix", ("-b", "-S", ".bak", "src", "dst"),
         files=PAIR + (("dst.bak", b"old backup"),)),
    Case("gnu", "cp", "backup-numbered", ("--backup=numbered", "src", "dst"),
         files=PAIR + (("dst.~3~", b"earlier"),)),
    Case("gnu", "cp", "backup-link", ("-b", "src", "link"),
         files=PAIR, links=(("link", "dst"),)),
    Case("gnu", "cp", "update-none", ("--update=none", "--remove-destination", "src", "dst"),
         files=PAIR, hardlinks=ALIASES),
    Case("gnu", "cp", "update-older", ("--update=older", "src", "dst"),
         files=PAIR, mtimes_ns=(("src", STAMP), ("dst", STAMP - 1))),
    Case("gnu", "cp", "update-skip-backup", ("--update=older", "-b", "src", "dst"),
         files=PAIR, mtimes_ns=(("src", STAMP), ("dst", STAMP + 1))),
]
