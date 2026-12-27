"""Directory merges used by the nixpkgs multiple-outputs hook."""

from command_cases import coreutils

CASES = [
    *coreutils("mv", "merge-outputs", ("-t", "dst", "src/doc", "src/man"),
               files=(("src/doc", b"d"), ("src/man/page", b"m"), ("dst/keep", b"k"))),
    *coreutils("mv", "target-long", ("--target-directory", "dst", "--", "-tool"),
               files=(("-tool", b"abc"),), dirs=("dst",)),
    *coreutils("mv", "replace-dir", ("-T", "new", "old"),
               files=(("new/file", b"payload"),), dirs=("old",)),
]
