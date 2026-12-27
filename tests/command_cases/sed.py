# SPDX-License-Identifier: Apache-2.0
"""GNU sed replacement case controls and match selection."""

from corpus import Case


CASES = [
    Case("gnu", "sed", "uppercase-whole", (r"s/match/\U&/g",),
         stdin=b"match and match\nskip\n"),
    Case("gnu", "sed", "capture-case-sections",
         ("-E", r"s/([a-z]+):([A-Z]+)/\U\1\L-\2\E:MiXeD/g"),
         stdin=b"foo:BAR a:BC\n"),
    Case("gnu", "sed", "case-once-resumes",
         (r"s/\([a-zA-Z]*\)!/\L\u\1\E:\U\l&\E/g",),
         stdin=b"fOO! AbC!\n"),
    Case("gnu", "sed", "empty-group-next-char", ("-E", r"s/(b?)-/\u\1x/g"),
         stdin=b"a-b-\n"),
    Case("gnu", "sed", "empty-group-end-case", ("-E", r"s/(b?)-/\u\1\Ex/g"),
         stdin=b"a-b-\n"),
    Case("gnu", "sed", "empty-group-next-match", ("-E", r"s/(b?)-/x\u\1/g"),
         stdin=b"a-b-\n"),
    Case("gnu", "sed", "unmatched-group-next-char", ("-E", r"s/(B)?-/\l\1X/g"),
         stdin=b"a-B-\n"),
    Case("gnu", "sed", "escaped-case-letter", (r"s/match/\\U&\\E/g",),
         stdin=b"match match\n"),
    Case("gnu", "sed", "case-flag", (r"s/match/x/I",), stdin=b"MATCH match\n"),
    Case("gnu", "sed", "second-match", (r"s/match/YES/2",),
         stdin=b"match\nmatch match match\n"),
    Case("gnu", "sed", "from-second-print", ("-n", r"s/abc/\L\u&\E!/2igp"),
         stdin=b"AbC abc ABC\naBc\n"),
    Case("gnu", "sed", "second-empty-match", (r"s/a*/X/2",),
         stdin=b"aab\nbb\naa\n"),
]
