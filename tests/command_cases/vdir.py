# SPDX-License-Identifier: Apache-2.0
"""Check vdir layouts with fixed metadata for long listings."""

from command_cases import coreutils
from corpus import Case

TREE = (("top/.cache", b""), ("top/z", b"last"), ("top/sub/a", b"first"))

CASES = [
    *coreutils("vdir", "almost-all", ("--almost-all", "-1", "top"), files=TREE),
    *coreutils("vdir", "include-dot-entries", ("-a1", "top"), files=TREE),
    *coreutils("vdir", "hidden-reverse", ("-1Ar", "top"), files=TREE),
    *coreutils("vdir", "directory-slash", ("-1p", "top"), files=TREE),
    *coreutils("vdir", "version-order", ("-1rv", "."), files=(("v10", b""), ("v2", b""))),
    *coreutils("vdir", "recursive", ("-1R", "top"), files=TREE),
    *coreutils("vdir", "empty-directory", ("-1", "empty"), dirs=("empty",)),
    *coreutils("vdir", "dash-path", ("-1", "--", "-l"), files=(("-l", b""),)),
    *coreutils("vdir", "classify-executable", ("-1F", "tool"),
               files=(("tool", b"run"),), modes=(("tool", 0o755),)),
    Case("gnu", "vdir", "dereference-executable", ("-1LF", "alias"),
         files=(("tool", b"run"),), modes=(("tool", 0o755),), links=(("alias", "tool"),)),
    Case("gnu", "vdir", "long-executable", ("-l", "tool"), files=(("tool", b"run"),),
         modes=(("tool", 0o755),), mtimes_ns=(("tool", 1600000000000000000),)),
    Case("gnu", "vdir", "no-color", ("-1", "--color=never", "tool"), files=(("tool", b""),)),
]
