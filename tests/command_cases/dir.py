# SPDX-License-Identifier: Apache-2.0
"""Check dir layouts with fixed metadata for long listings."""

from command_cases import coreutils
from corpus import Case

FILES = (("a", b"longest"), ("z", b"z"), (".hidden", b""), ("sub/item", b""))

CASES = [
    *coreutils("dir", "almost-all", ("-1A", "."), files=FILES),
    *coreutils("dir", "reverse", ("-1r", "."), files=FILES),
    *coreutils("dir", "classify", ("-1F", "."), files=FILES, links=(("alias", "a"),)),
    *coreutils("dir", "directory-operand", ("-1d", "sub"), files=FILES),
    *coreutils("dir", "relative-paths", ("-1", "sub/item", "a"), files=FILES),
    *coreutils("dir", "size-order", ("-1S", "z", "a"), files=FILES),
    *coreutils("dir", "version-order", ("-1v", "."), files=(("v10", b""), ("v2", b""))),
    *coreutils("dir", "dash-name", ("-1", "--", "-A"), files=(("-A", b"data"),)),
    *coreutils("dir", "classify-executable", ("-1F", "tool"),
               files=(("tool", b"run"),), modes=(("tool", 0o755),)),
    Case("gnu", "dir", "dereference-executable", ("-1LF", "alias"),
         files=(("tool", b"run"),), modes=(("tool", 0o755),), links=(("alias", "tool"),)),
    Case("gnu", "dir", "long-executable", ("-l", "tool"), files=(("tool", b"run"),),
         modes=(("tool", 0o755),), mtimes_ns=(("tool", 1600000000000000000),)),
    Case("gnu", "dir", "no-color", ("-1", "--color=never", "tool"), files=(("tool", b""),)),
]
