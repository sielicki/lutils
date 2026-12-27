# SPDX-License-Identifier: Apache-2.0
"""Use -1 for deterministic listings without time-dependent metadata."""

from command_cases import coreutils

TREE = (("top/.cache", b""), ("top/z", b"last"), ("top/sub/a", b"first"))

CASES = [
    *coreutils("vdir", "almost-all", ("--almost-all", "-1", "top"), files=TREE),
    *coreutils("vdir", "include-dot-entries", ("-a1", "top"), files=TREE),
    *coreutils("vdir", "hidden-reverse", ("-1Ar", "top"), files=TREE),
    *coreutils("vdir", "directory-slash", ("-1p", "top"), files=TREE),
    *coreutils("vdir", "recursive", ("-1R", "top"), files=TREE),
    *coreutils("vdir", "empty-directory", ("-1", "empty"), dirs=("empty",)),
    *coreutils("vdir", "dash-path", ("-1", "--", "-l"), files=(("-l", b""),)),
]
