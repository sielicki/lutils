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
