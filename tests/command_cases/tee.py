# SPDX-License-Identifier: Apache-2.0
"""GNU tee option handling, destination order, and failure policy."""

from corpus import Case


DATA = b"one\x00two\xff\n"
EXISTING = (("dst", b"original\n"),)

CASES = [
    Case("gnu", "tee", "pipe-mode", ("-p", "dst"), stdin=DATA, files=EXISTING),
    Case("gnu", "tee", "exit-mode", ("--output-error=exit", "dst"), stdin=DATA, files=EXISTING),
    Case("gnu", "tee", "append-cluster", ("dst", "-aip", "other"), stdin=DATA, files=EXISTING),
    Case("gnu", "tee", "optional-mode", ("--output-error", "exit", "--", "-p"), stdin=DATA),
    Case("gnu", "tee", "warn-open", ("--output-error=warn", "missing/out", "dst"), stdin=DATA),
    Case("gnu", "tee", "exit-open", ("--output-error=exit", "first", "missing/out", "dst"),
         stdin=DATA, files=EXISTING),
    Case("gnu", "tee", "exit-nopipe-open", ("--output-error=exit-nopipe", "dir", "dst"),
         stdin=DATA, dirs=("dir",)),
    Case("gnu", "tee", "last-mode", ("--output-error=exit", "-p", "missing/out", "dst"), stdin=DATA),
    Case("gnu", "tee", "invalid-mode", ("dst", "--output-error=bad"), stdin=DATA, files=EXISTING),
    Case("gnu", "tee", "ambiguous-mode", ("--output-error=e", "dst"), stdin=DATA),
]
