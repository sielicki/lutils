# SPDX-License-Identifier: Apache-2.0
"""Compare exit status for true and false expressions on private files."""

from command_cases import coreutils

FILES = (("file", b"\x00"), ("empty", b""))
LINKS = (("alias", "file"), ("broken", "missing"))

CASES = [
    case
    for name, args in (
        ("no-expression", ()),
        ("empty-string", ("",)),
        ("literal-operator", ("-n",)),
        ("negated-nonempty", ("!", "-n", "value")),
        ("negative-integers", ("-7", "-lt", "-5")),
        ("false-order", ("8", "-le", "7")),
        ("nonempty-binary", ("-s", "file")),
        ("zero-bytes", ("-s", "empty")),
        ("follow-alias", ("-f", "alias")),
        ("dangling-link", ("-L", "broken")),
        ("missing-target", ("-e", "broken")),
        ("directory", ("-d", "folder")),
    )
    for case in coreutils("test", name, args, files=FILES, links=LINKS, dirs=("folder",))
]

CASES += [
    case
    for name, args in (
        ("same-hard-link", ("src", "-ef", "alias")),
        ("same-through-symlink", ("via", "-ef", "src")),
        ("equal-content-distinct-files", ("src", "-ef", "other")),
        ("dangling-self", ("broken", "-ef", "broken")),
        ("missing-right", ("src", "-ef", "missing")),
        ("negated-missing-left", ("!", "missing", "-ef", "src")),
        ("effective-owner", ("-O", "src")),
        ("effective-group", ("-G", "src")),
        ("dangling-owner", ("-O", "broken")),
        ("negated-dangling-group", ("!", "-G", "broken")),
    )
    for case in coreutils("test", name, args, files=(("src", b"x"), ("other", b"x")),
                          hardlinks=(("alias", "src"),),
                          links=(("via", "alias"), ("broken", "missing")))
]
