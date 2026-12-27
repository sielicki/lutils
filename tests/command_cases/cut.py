# SPDX-License-Identifier: Apache-2.0
"""Compare range boundaries and output separators in both locales."""

from command_cases import coreutils

CASES = [
    *coreutils("cut", "separate-bytes", ("-b1,3", "--output-delimiter=,"),
               stdin=b"a:b:c\n\nx\n\xff:\0"),
    *coreutils("cut", "adjacent-bytes", ("-b1-2,3-4", "--output-delimiter=:"),
               stdin=b"aa,bb,cc\nno-delim\nabc\nab"),
    *coreutils("cut", "adjacent-chars", ("-c1-2,3-4", "--output-delimiter=,"),
               stdin=b"abcdef\nxy\n"),
    *coreutils("cut", "overlap-and-adjacency",
               ("-b6-,3-4,1-3,2,5", "--output-delimiter=::"),
               stdin=b"abcdefgh\n12345\n12"),
    *coreutils("cut", "complement-overlap",
               ("-zb2-3,3-4,6", "--complement", "--output-delimiter=|"),
               stdin=b"abcde\nfg\0a\0\0xyz"),
    *coreutils("cut", "char-complement",
               ("-c2,4-", "--complement", "--output-delimiter", "=>"),
               stdin=b"abcde\nxy\n"),
    *coreutils("cut", "multibyte-positions", ("-c1,3", "--output-delimiter=:"),
               stdin="éa中b\n".encode()),
    *coreutils("cut", "empty-output-delimiter",
               ("-d:", "-f2,4", "--complement", "--output-delimiter="),
               stdin=b":a::b:c\nplain\nx:y:z"),
    *coreutils("cut", "nul-fields", ("-d", "", "-s", "-f2"),
               stdin=b"a\0b\0c\nplain\n\0x"),
    *coreutils("cut", "range-across-reads", ("-b65535-65537,65539-", "--output-delimiter=/"),
               stdin=b"x" * 65534 + b"abcdef\nshort"),
]
