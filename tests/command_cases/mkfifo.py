# SPDX-License-Identifier: Apache-2.0
"""FIFO creation and path handling against GNU and uutils."""

from command_cases import coreutils


CASES = [
    *coreutils("mkfifo", "sibling-directories", ("in/pipe", "out/pipe", "pipe"),
               dirs=("in", "out"), files=(("in/keep", b"unchanged"),)),
    *coreutils("mkfifo", "single-dash", ("-",)),
    *coreutils("mkfifo", "option-like-names", ("first", "--", "-m", "--help", "--")),
    *coreutils("mkfifo", "literal-whitespace", (" pipe ", "tab\there", "line\nbreak")),
    *coreutils("mkfifo", "unicode-spellings", ("caf\u00e9", "cafe\u0301")),
    *coreutils("mkfifo", "max-component", ("p" * 255,)),
    *coreutils("mkfifo", "dot-components", ("./dir//./sub/../.pipe",),
               dirs=("dir/sub",)),
    *coreutils("mkfifo", "symlink-parent", ("alias/in", "alias/../out"),
               dirs=("real/sub",), links=(("alias", "real/sub"),)),
]
