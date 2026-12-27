# SPDX-License-Identifier: Apache-2.0
"""GNU mkdir reports successful creations and applies explicit modes to leaves."""

from corpus import Case


CASES = [
    Case("gnu", "mkdir", "verbose-parents", ("-vp", "a/b")),
    Case("gnu", "mkdir", "symbolic-private", ("-m", "u=rwx,go=", "tree")),
    Case("gnu", "mkdir", "verbose-shared-parents",
         ("--verbose", "--parents", "base/lib/a", "base/lib/b", "base/lib/a", "base"),
         dirs=("base",)),
    Case("gnu", "mkdir", "verbose-existing-link",
         ("-pv", "--mode=u=rwX,g=u,o=", "alias", "alias/new/leaf", "out"),
         dirs=("out",), modes=(("out", 0o711),), links=(("alias", "out"),)),
    Case("gnu", "mkdir", "attached-mode", ("-pvmgo-w", "tree/child")),
    Case("gnu", "mkdir", "verbose-literals", ("-v", "--", "-vp", "a b", "don't")),
    Case("gnu", "mkdir", "verbose-continue", ("-vp", "file/bad", "new/ok"),
         files=(("file", b"keep"),)),
    Case("gnu", "mkdir", "invalid-symbolic-mode", ("-vp", "early/a", "-m", "u=z", "later")),
]
