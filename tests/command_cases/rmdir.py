# SPDX-License-Identifier: Apache-2.0
"""Compare attempted removals and the surviving tree in isolated fixtures."""

from corpus import Case


CASES = [
    Case("gnu", "rmdir", "verbose-parents", ("-pv", "a/b"),
         dirs=("a/b",), files=(("tree/f", b""),)),
    Case("gnu", "rmdir", "repeated-flags", ("a//b/c///", "-vppv"), dirs=("a/b/c",)),
    Case("gnu", "rmdir", "verbose-literal-names", ("--verbose", "--", "-pv", "two words", "don't"),
         dirs=("-pv", "two words", "don't")),
    Case("gnu", "rmdir", "nonempty-parent", ("--parents", "--verbose", "root/sub/leaf", "last"),
         dirs=("root/sub/leaf", "last"), files=(("root/sub/keep", b"keep"),)),
    Case("gnu", "rmdir", "ignored-parent", ("-vp", "--ignore-fail-on-non-empty", "root/sub/leaf"),
         dirs=("root/sub/leaf",), files=(("root/sub/keep", b"keep"),)),
    Case("gnu", "rmdir", "failed-leaf", ("-pv", "absent/child", "last"),
         dirs=("absent", "last")),
    Case("gnu", "rmdir", "invalid-group", ("untouched", "-vxp"), dirs=("untouched",)),
]
