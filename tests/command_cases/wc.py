# SPDX-License-Identifier: Apache-2.0
"""Chunk boundaries and GNU wc's NUL-delimited file lists."""

from command_cases import coreutils
from corpus import Case


CASES = coreutils("wc", "word-across-read-boundary", ["-w", "input"],
                  files=(("input", b"a" * (4 * 1024 * 1024 + 3) + b" b\n"),))

DATA = (("a", b"one two\nthree\n"), ("b", b"four\n"))

CASES += [
    Case("gnu", "wc", "files0-regular", ("--files0-from=names",),
         files=DATA + (("names", b"a\0b\0"),)),
    Case("gnu", "wc", "files0-stdin", ("--files0-from", "-", "-lc"),
         stdin=b"b\0a\0b", files=DATA),
    Case("gnu", "wc", "files0-literal-names", ("-w", "--total=never", "--files0-from=names"),
         files=(("names", b"--help\0with space\0line\nbreak\0"), ("--help", b"one"),
                ("with space", b"two words"), ("line\nbreak", b"three words here"))),
    Case("gnu", "wc", "files0-stdin-operand", ("--files0-from=names",),
         stdin=b"input here\n", files=DATA + (("names", b"-\0b\0"),)),
    Case("gnu", "wc", "files0-repeated", ("--files0-from=missing", "--files0-from=-", "-Lwc",
                                         "--total=only"), stdin=b"a\0b\0", files=DATA),
    Case("gnu", "wc", "files0-empty-list", ("--files0-from=empty",),
         stdin=b"unused input", files=(("empty", b""),)),
    Case("gnu", "wc", "files0-empty-total", ("--files0-from=-", "--total=always")),
    Case("gnu", "wc", "files0-empty-name", ("--files0-from=names",),
         files=DATA + (("names", b"\0a\0"),)),
    Case("gnu", "wc", "files0-errors-continue", ("--files0-from=-",),
         stdin=b"a\0-\0\0missing\0b\0", files=DATA),
    Case("gnu", "wc", "files0-missing-list", ("--total=always", "--files0-from=no list")),
    Case("gnu", "wc", "files0-directory-list", ("--total=always", "--files0-from=.")),
    Case("gnu", "wc", "files0-extra-operand", ("a", "--files0-from=missing", "b")),
    Case("gnu", "wc", "files0-missing-argument", ("--files0-from",)),
]
