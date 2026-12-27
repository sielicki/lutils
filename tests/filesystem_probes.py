# SPDX-License-Identifier: Apache-2.0
"""Bounded filesystem cases for differential comparison in fresh directories."""

from corpus import Case


def filesystem_probes() -> list[Case]:
    out: list[Case] = []

    # Keep the referent visible in the snapshot when an applet replaces a link.
    for kind, files, dirs, links in (
        ("file", (("entry", b"longer contents"),), (), ()),
        ("empty", (("entry", b""),), (), ()),
        ("file-link", (("target", b"keep"),), (), (("entry", "target"),)),
        ("dangling", (), (), (("entry", "missing"),)),
        ("directory", (), ("entry",), ()),
        ("directory-link", (("target/keep", b"keep"),), (), (("entry", "target"),)),
    ):
        # A second operand also exposes commands that stop on the first error.
        for util, action, args in (
            ("cp", "copy-to", ("source", "entry")),
            ("mv", "move-to", ("-f", "source", "entry")),
            ("ln", "hard-link-to", ("source", "entry")),
            ("mkdir", "child-of", ("-p", "-m", "750", "entry/child", "later/sub")),
            ("truncate", "resize", ("-s", "2", "entry", "absent", "source")),
            ("truncate", "no-create", ("-c", "-s", "2", "entry", "absent", "source")),
            ("rm", "remove", ("-d", "entry", "source")),
            ("rm", "trailing-slash", ("-d", "entry/", "source")),
        ):
            out.append(Case("gnu", util, f"{action}-{kind}", args=args,
                            files=(("source", b"a\0b"), *files), dirs=dirs, links=links))

    # With -L a successful hard link must share the referent's inode.
    for kind, target in (("live", "data"), ("dangling", "missing")):
        for mode, flag in (("logical", "-L"), ("physical", "-P")):
            out.append(Case("gnu", "ln", f"{mode}-{kind}-link",
                            args=(flag, "alias", "copy"), files=(("data", b"data"),),
                            links=(("alias", target),)))

    # Contrast a missing final component with a missing parent in a link chain.
    for kind, target in (("existing", "dir/file"), ("missing-leaf", "dir/new"),
                         ("missing-parent", "absent/new")):
        for mode, flags in (("raw", ()), ("canonical", ("-f",)),
                            ("existing", ("-e",)), ("missing", ("-m",))):
            out.append(Case("gnu", "readlink", f"{mode}-chain-{kind}",
                            args=(*flags, "-z", "first", "last"),
                            files=(("dir/file", b"data"),),
                            links=(("first", "middle"), ("middle", target),
                                   ("last", "dir/file"))))
    return out
