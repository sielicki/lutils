# SPDX-License-Identifier: Apache-2.0
"""GNU readlink delimiters and diagnostics for raw and canonical targets."""

from corpus import Case


LINKS = (("first", "./file"), ("second", "missing/leaf"), ("-v", "target\n"))
FILES = (("file", b"data"), ("regular file", b""))


def link_case(name, *args):
    return Case("gnu", "readlink", name, args, files=FILES, links=LINKS)


CASES = [
    link_case("no-newline", "-n", "first"),
    link_case("verbose-success", "-v", "second"),
    link_case("long-options", "--no-newline", "--verbose", "--", "-v"),
    link_case("suppress-zero", "-zn", "first"),
    link_case("warn-multiple", "--no-newline", "first", "second"),
    link_case("warn-mixed-zero", "-nvz", "file", "first", "absent", "second"),
    link_case("verbose-errors", "first", "--verbose", "regular file", "absent", "second"),
    link_case("verbose-then-quiet", "-v", "--quiet", "file", "second"),
    link_case("quiet-then-verbose", "--silent", "-v", "file", "first"),
    link_case("canonical-no-newline", "-fn", "first"),
    link_case("existing-verbose", "-ev", "second", "first"),
    link_case("missing-operand", "-n"),
    Case("gnu", "readlink", "cycle", ("-fv", "loop"), links=(("loop", "loop"),)),
    Case("gnu", "readlink", "canonical-chain-leaf", ("--canonicalize", "-n", "a"),
         dirs=("dir",), links=(("a", "b"), ("b", "dir/new"))),
    Case("gnu", "readlink", "missing-chain-parent", ("--canonicalize-missing", "-n", "a"),
         links=(("a", "b"), ("b", "absent/new"))),
    Case("gnu", "readlink", "missing-link-before-suffix", ("-fv", "a/child", "last"),
         links=(("a", "absent"), ("last", "new"))),
]
