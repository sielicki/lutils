# SPDX-License-Identifier: Apache-2.0
"""GNU tac searches backwards and attaches the actual matched separator."""

from corpus import Case


CASES = [
    Case("gnu", "tac", "before-trailing", ("-b", "-s", ","), stdin=b"a,b:c,"),
    Case("gnu", "tac", "regex-trailing", ("-r", "-s", "[,:]"), stdin=b"a,b:c,"),
    Case("gnu", "tac", "literal-trailing", ("--separator=,",), stdin=b"a,b:c,"),
    Case("gnu", "tac", "adjacent-separators", ("--before", "--separator", "::"),
         stdin=b"::first::::last::"),
    Case("gnu", "tac", "overlapping", ("-saa",), stdin=b"xaaay"),
    Case("gnu", "tac", "nul-separator", ("-s", ""), stdin=b"\xff\0a\n\0\x80"),
    Case("gnu", "tac", "option-as-value", ("-s", "--help"), stdin=b"a--helpb"),
    Case("gnu", "tac", "last-separator", ("-s:", "a", "--separator=,", "--", "-b"),
         files=(("a", b"x,:y,"), ("-b", b"p,q"))),
    Case("gnu", "tac", "before-regex", ("-brs", r"\._+"), stdin=b"a._b.__c.___"),
    Case("gnu", "tac", "regex-line-starts", ("--regex", "--separator=^"), stdin=b"a\nb\nc\n"),
    Case("gnu", "tac", "regex-empty-pattern", ("-rs", ""), stdin=b"a\nb\n"),
]
