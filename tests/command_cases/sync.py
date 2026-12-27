# SPDX-License-Identifier: Apache-2.0
"""All paths are private fixtures. No invocation requests system-wide sync."""

from command_cases import coreutils
from corpus import Case

FILES = (("empty", b""), ("data", b"abc\0xyz"))

CASES = [
    *coreutils("sync", "regular-file", ("data",), files=FILES),
    *coreutils("sync", "multiple-files", ("empty", "data"), files=FILES),
    *coreutils("sync", "only-data", ("-d", "data"), files=FILES),
    *coreutils("sync", "symlink", ("--data", "alias"), files=FILES,
               links=(("alias", "data"),)),
    *coreutils("sync", "dash-path", ("--", "-d"), files=(("-d", b"data"),)),
    Case("gnu", "sync", "continue-after-errors", ("missing file", "data", "lost"),
         files=FILES),
]
