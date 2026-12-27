# SPDX-License-Identifier: Apache-2.0
"""FIFO creation and path handling against GNU and uutils."""

from command_cases import coreutils
from corpus import Case


CASES = [
    Case("gnu", "mkfifo", "mode-octal", ("--mode=640", "pipe")),
    Case("gnu", "mkfifo", "mode-symbolic", ("-m", "u=rw,g=r", "pipe")),
    Case("gnu", "mkfifo", "mode-copy", ("-mg=u,o=,a+X", "one", "two")),
    Case("gnu", "mkfifo", "mode-last", ("one", "-m888", "--mode", "660", "--", "-two")),
    Case("gnu", "mkfifo", "mode-zero", ("-m=000", "private")),
    Case("gnu", "mkfifo", "invalid-mode", ("one", "--mode=888", "two")),
    Case("gnu", "mkfifo", "special-bits", ("-m", "u+s", "pipe")),
    Case("gnu", "mkfifo", "existing-targets", ("-m666", "kept", "alias", "new"),
         files=(("kept", b"unchanged"),), modes=(("kept", 0o600),), links=(("alias", "kept"),)),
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
