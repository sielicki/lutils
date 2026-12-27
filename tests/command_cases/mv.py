# SPDX-License-Identifier: Apache-2.0
"""Directory merges used by the nixpkgs multiple-outputs hook."""

from command_cases import coreutils
from corpus import Case

CASES = [
    *coreutils("mv", "merge-outputs", ("-t", "dst", "src/doc", "src/man"),
               files=(("src/doc", b"d"), ("src/man/page", b"m"), ("dst/keep", b"k"))),
    *coreutils("mv", "target-long", ("--target-directory", "dst", "--", "-tool"),
               files=(("-tool", b"abc"),), dirs=("dst",)),
    *coreutils("mv", "replace-dir", ("-T", "new", "old"),
               files=(("new/file", b"payload"),), dirs=("old",)),
    Case("gnu", "mv", "font-targets", ("-vt", "fonts", "space name", "mono"),
         files=(("space name", b"a"), ("mono", b"b")), dirs=("fonts",)),
    Case("gnu", "mv", "verbose-escaping", ("--verbose", "don't", "tab\tname"),
         files=(("don't", b"x"),)),
]
