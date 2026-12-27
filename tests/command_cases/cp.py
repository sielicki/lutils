"""Copy contracts from package installation hooks."""

from command_cases import coreutils
from corpus import Case

CASES = [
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
