# SPDX-License-Identifier: Apache-2.0
"""GNU realpath resolves tree/link/.. to tree with -L and tree/nested with -P."""

from corpus import Case


TREE = dict(dirs=("tree/nested/leaf",), links=(("tree/link", "nested/leaf"),))

CASES = [
    Case("gnu", "realpath", "logical-parent", ("-L", "tree/link/..", "tree/link"), **TREE),
    Case("gnu", "realpath", "physical-parent", ("-P", "tree/link/..", "tree/link"), **TREE),
    Case("gnu", "realpath", "logical-relative-origin",
         ("--logical", "--relative-to=tree/link/..", "tree/link", "tree/nested"), **TREE),
    Case("gnu", "realpath", "physical-relative-base",
         ("--logical", "--physical", "--relative-base=tree/link/..", "tree", "tree/link"), **TREE),
    Case("gnu", "realpath", "logical-after-strip",
         ("-PsL", "tree/link/../link/new", "tree/link/../future"), **TREE),
    Case("gnu", "realpath", "strip-after-logical", ("-Ls", "tree/link"), **TREE),
    Case("gnu", "realpath", "logical-missing",
         ("-Lm", "absent/../tree/link/new/file", "tree/link/../new/file"), **TREE),
    Case("gnu", "realpath", "logical-existing",
         ("-Le", "tree/link/../missing", "tree/link/.."), **TREE),
    Case("gnu", "realpath", "logical-missing-parent",
         ("-L", "absent/../tree", "tree/link/../new"), **TREE),
]
