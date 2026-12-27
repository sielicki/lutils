# SPDX-License-Identifier: Apache-2.0
"""Check blank selection, hard wrapping and byte preservation."""

from command_cases import coreutils
from corpus import Case


CASES = [
    *coreutils("fold", "short-spaces", ("-sw", "8"), stdin=b"some text here\n"),
    *coreutils("fold", "long-spaces", ("--spaces", "--width=8"), stdin=b"some text here\n"),
    *coreutils("fold", "last-blank", ("-s", "-w5"), stdin=b"a  b cdef\n\n  abcd   ef"),
    *coreutils("fold", "long-word", ("-sw4",), stdin=b"ab cdefghijkl\nwxyz\n"),
    *coreutils("fold", "columns", ("-s", "-w", "4"), stdin=b"ab\tcd\bef\rghi\nabc def ghi"),
    *coreutils("fold", "byte-spaces", ("-bsw4",), stdin=b"a\tbcdef\nab c\rd\b\n"),
    Case("gnu", "fold", "wide-spaces", ("--spaces", "--width", "4"),
         stdin="é中 e\u0301ab\n中中 x".encode()),
    Case("gnu", "fold", "split-character", ("-sw8",),
         stdin=b"abc\n" * 16383 + b"ab " + "界word".encode()),
    Case("gnu", "fold", "invalid-bytes", ("-bsw4",), stdin=b"ab \xffxy\xe2\x82"),
    Case("gnu", "fold", "literal-file", ("-sw4", "--", "-sw"),
         files=(("-sw", b"a bcde\nf ghij"),)),
]
