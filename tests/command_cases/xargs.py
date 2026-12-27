# SPDX-License-Identifier: Apache-2.0
"""Compare invocation boundaries and argument contents with GNU findutils."""

from corpus import Case


# A format repeated by printf alone cannot distinguish one invocation from many.
RECORD = ("sh", "-c", r"""printf '%s:' "$#"; printf '<%s>' "$@"; printf '\n'""", "record")
FIXED_BYTES = sum(len(arg.encode()) + 1 for arg in RECORD)

CASES = [
    Case("gnu", "xargs", "logical-lines", ("-L1", *RECORD),
         stdin=b"one 'two words'\n\nthree \nfour\tfive\nsix"),
    Case("gnu", "xargs", "two-lines", ("--max-lines=2", *RECORD),
         stdin=b"a b\n  \nc\\ d\n'' f\nlast\nend\n"),
    Case("gnu", "xargs", "delimited-lines", ("-0L2", *RECORD),
         stdin=b"a\nb\0\0c d\0"),
    Case("gnu", "xargs", "end-marker", ("-E", "STOP", *RECORD),
         stdin=b"a b\nSTOP\nignored\n"),
    Case("gnu", "xargs", "end-marker-partial", ("--eof=STOP", "-n2", *RECORD),
         stdin=b"one two three STOP ignored\n'unclosed"),
    Case("gnu", "xargs", "arg-file-stdin", ("-a", "args", "sh", "-c",
         'read line && printf "%s:%s:%s" "$line" "$1" "$2"', "sh"),
         stdin=b"child input\n", files=(("args", b"one 'two words'\n"),)),
    Case("gnu", "xargs", "arg-file-lines", ("--arg-file=names", "-L", "1", *RECORD),
         stdin=b"unused\n", files=(("names", b"first second\nthird\n"),)),
    Case("gnu", "xargs", "max-chars-short", ("-s", "40", "echo", "BEGIN"),
         stdin=b"abcdefghijklm nopqrstuvwxyz z\nshort tail\n"),
    Case("gnu", "xargs", "max-chars-utf8", (f"--max-chars={FIXED_BYTES + 6}", *RECORD),
         stdin="é '' a b c d end".encode()),
    Case("gnu", "xargs", "max-chars-and-count", ("-s10", "-n2", "echo"),
         stdin=b"a b c dddd e f\n"),
    Case("gnu", "xargs", "trace-batches", ("-tn2", "printf", "<%s>"),
         stdin=b"a 'b c' '' d\n"),
    Case("gnu", "xargs", "trace-replacement", ("--verbose", "-I@", "printf", "%s", "x=@"),
         stdin=b"one two\nthree\n"),
    Case("gnu", "xargs", "strict-size", ("-x", "-s8", "-n2", "echo"),
         stdin=b"a b\n"),
    Case("gnu", "xargs", "line-exceeds-size", ("-L1", "-s8", "echo"),
         stdin=b"a b\n"),
    # A completed invocation creates "one" before the next argument exceeds -s.
    Case("gnu", "xargs", "completed-before-oversize", ("-n1", "-s10", "touch"),
         stdin=b"one toolong\n"),
    Case("gnu", "xargs", "line-overrides-count", ("-n1", "-L1", *RECORD),
         stdin=b"a b\nc\n"),
]
