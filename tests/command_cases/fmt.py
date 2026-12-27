# SPDX-License-Identifier: Apache-2.0
"""GNU paragraph formatting, including mixed margins and sentence spacing."""

from corpus import Case


QUOTED = b"> alpha beta gamma\n> delta    epsilon\n"
INDENTED = b"  one two\n  three four\n\n five six"
SENTENCES = b"Yes.  No!\nMaybe?   Last line."

CASES = [
    Case("gnu", "fmt", "split-quoted", ("-s", "-w", "12"), stdin=QUOTED),
    Case("gnu", "fmt", "uniform-quoted", ("-u", "-w", "12"), stdin=QUOTED),
    Case("gnu", "fmt", "crown-quoted", ("-c", "-w", "12"), stdin=QUOTED),
    Case("gnu", "fmt", "tagged-quoted", ("-t", "-w", "12"), stdin=QUOTED),
    Case("gnu", "fmt", "prefix-quoted", ("-p", "> ", "-w", "12"), stdin=QUOTED),
    Case("gnu", "fmt", "split-indent", ("--split-only", "-w14"), stdin=INDENTED),
    Case("gnu", "fmt", "uniform-indent", ("--uniform-spacing", "--width=14"), stdin=INDENTED),
    Case("gnu", "fmt", "split-sentences", ("-s", "-w14"), stdin=SENTENCES),
    Case("gnu", "fmt", "uniform-sentences", ("-u", "-w14"), stdin=SENTENCES),
    Case("gnu", "fmt", "clustered", ("-suw40",), stdin=b"One.    Two\nThree  four\n"),
    Case("gnu", "fmt", "crown-margin", ("--crown-margin", "-w16"),
         stdin=b"Entry\n    alpha beta\n    gamma delta\n"),
    Case("gnu", "fmt", "tagged-margin", ("--tagged-paragraph", "-w24"),
         stdin=b"One\nTwo\n    with details\nThree\n"),
    Case("gnu", "fmt", "prefix-boundaries", ("--prefix=> ", "-w20"),
         stdin=b"plain   text\n  > one\n  > two\n>without gap\n> three\n> four\n"),
    Case("gnu", "fmt", "protect-option-operand", ("-u", "--", "-t"),
         files=(("-t", b"One!\nMore   words\n"),)),
]
