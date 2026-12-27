# SPDX-License-Identifier: Apache-2.0
"""Reference inputs for pathchk mode selection, byte limits and error order."""

from command_cases import coreutils
from corpus import Case


# Each component uses all 14 portable bytes, and the final slash is byte 255.
PORTABLE_PATH = ("a" * 14 + "/") * 17

CASES = [
    *coreutils("pathchk", "linked-directory",
               ("alias/report 1", "alias/./new", "alias//"),
               files=(("docs/report 1", b"data"),), links=(("alias", "docs"),)),
    *coreutils("pathchk", "native-byte-limit", ("é" * 127 + "x",)),
    *coreutils("pathchk", "basic-leading-hyphens",
               ("-p", "--", "-file", "dir//-child", "-")),
    *coreutils("pathchk", "extra-allows-spaces",
               ("-P", "long directory name/report 1", "dir/.hidden-file")),
    *coreutils("pathchk", "portable-limits",
               ("--portability", PORTABLE_PATH, "./A_9.x-y//")),
    # GNU checks the length of later components even after a missing directory.
    Case("gnu", "pathchk", "missing-parent-limit",
         args=("missing/" + "x" * 256,)),
    Case("gnu", "pathchk", "trailing-slash-overflow",
         args=("-p", PORTABLE_PATH + "/")),
    Case("gnu", "pathchk", "extra-mixed-operands",
         args=("-P", "--", "-first", "ok", "", "a-b//-child", "last")),
    Case("gnu", "pathchk", "hyphen-before-character",
         args=("-p", "-P", "bad@name/-child")),
    Case("gnu", "pathchk", "first-invalid-character",
         args=("-p", "dir/a:b?c", "ok", "file#1")),
]
