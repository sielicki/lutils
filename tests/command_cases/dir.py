# SPDX-License-Identifier: Apache-2.0
"""Stable one-per-line mode avoids timestamps and terminal width."""

from command_cases import coreutils

FILES = (("a", b"longest"), ("z", b"z"), (".hidden", b""), ("sub/item", b""))

CASES = [
    *coreutils("dir", "almost-all", ("-1A", "."), files=FILES),
    *coreutils("dir", "reverse", ("-1r", "."), files=FILES),
    *coreutils("dir", "classify", ("-1F", "."), files=FILES, links=(("alias", "a"),)),
    *coreutils("dir", "directory-operand", ("-1d", "sub"), files=FILES),
    *coreutils("dir", "relative-paths", ("-1", "sub/item", "a"), files=FILES),
    *coreutils("dir", "size-order", ("-1S", "z", "a"), files=FILES),
    *coreutils("dir", "dash-name", ("-1", "--", "-A"), files=(("-A", b"data"),)),
]
