# SPDX-License-Identifier: Apache-2.0
from command_cases import coreutils
from corpus import Case


CASES = [
    # GNU quotes the stdin label. The differential sweep also checks uutils.
    Case("gnu", "tail", "verbose-stdin", ("-v", "-n1"), stdin=b"first\nlast\n"),
    Case("gnu", "tail", "verbose-nul-stdin", ("-zv", "-n1"), stdin=b"a\0b\0c\0"),
    Case("gnu", "tail", "verbose-empty-stdin", ("-v", "-c", "+1")),
    *coreutils("tail", "clustered-file", ("-zvn1", "--", "-zv"),
               files=(("-zv", b"a\0b\nc\0"),)),
    *coreutils("tail", "clustered-quiet", ("-zqn", "1", "one", "two"),
               files=(("one", b"a\0b"), ("two", b"c\0d"))),
]
