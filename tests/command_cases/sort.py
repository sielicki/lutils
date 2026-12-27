# SPDX-License-Identifier: Apache-2.0
"""Reference cases for sort keys, with the Nixpkgs strip hook as a regression."""

from command_cases import coreutils
from corpus import Case


CASES = [
    *coreutils("sort", "strip-dedup", ["-t,", "-k1,1", "-u", "-z"],
               stdin=b"1-3,lib/z\0" b"1-3,lib/a\0" b"1-2,lib/a, b\nc\0"),
    *coreutils("sort", "field-number", ["--field-separator=:", "--key=2,2n"],
               stdin=b"z:2\ny:10\na:02\nc:-1\n"),
    *coreutils("sort", "multiple-keys", ["-k", "1,1", "-k2,2nr"],
               stdin=b"a 2\nb 1\na 10\nb 3\n"),
    *coreutils("sort", "field-to-end", ["-t:", "-k2", "-u"],
               stdin=b"a:john:b\nb:john:a\nc:john:b\n"),
    *coreutils("sort", "field-stable-check", ["-sC", "-k2,2n"],
               stdin=b"z 2\na 02\ny 5\n"),
    Case("gnu", "sort", "field-offsets", ("-k2.2b,2.3", "-s"),
         stdin=b"b   i19\na  i21\nc   i11\n"),
    Case("gnu", "sort", "field-empty", ("-t", ",", "-k2,2", "-u"),
         stdin=b"z,,last\na,\nnone\nb,b,xxx\nc,a,xxx"),
]
