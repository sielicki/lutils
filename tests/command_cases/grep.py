"""Find a literal split across the read boundary."""

from corpus import Case


CASES = [
    Case("gnu", "grep", "fixed-chunk-crossing", ("-F", "xyz", "input"),
         files=(("input", b"a" * (4 * 1024 * 1024 - 2) + b"xyz\n"),)),
]
