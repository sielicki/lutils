# SPDX-License-Identifier: Apache-2.0
"""Compare removal policies within independent GNU reference fixtures."""

from corpus import Case


CASES = [
    Case("gnu", "rm", "interactive-never", ("--interactive=never", "dst"),
         files=(("dst", b"remove"), ("keep", b"stay"))),
    Case("gnu", "rm", "cancel-prompt", ("-i", "--interactive=never", "dst"),
         stdin=b"n\n", files=(("dst", b"remove"),)),
    Case("gnu", "rm", "never-missing", ("--interactive=never", "absent")),
    Case("gnu", "rm", "never-force", ("-f", "--interactive=never", "absent")),
    Case("gnu", "rm", "one-file-system", ("--one-file-system", "-r", "dir"),
         files=(("dir/sub/file", b"remove"), ("keep/file", b"stay")),
         links=(("dir/alias", "../keep"),)),
    Case("gnu", "rm", "preserve-root-all", ("--preserve-root=all", "-r", "dir"),
         files=(("dir/nested/file", b"remove"), ("keep/file", b"stay"))),
    Case("gnu", "rm", "multiple-roots",
         ("-rf", "first", "sub/second/", "--one-file-system", "--preserve-root=all"),
         files=(("first/file", b"one"), ("sub/second/file", b"two"), ("keep", b"stay"))),
    Case("gnu", "rm", "preserve-symbolic-link", ("--preserve-root=all", "-r", "alias"),
         files=(("dir/file", b"stay"),), links=(("alias", "dir"),)),
]
