# SPDX-License-Identifier: Apache-2.0
"""Keep shuf output independent of the random permutation."""

from command_cases import coreutils


CASES = [
    *coreutils("shuf", "binary-unterminated", ("-",), stdin=b"left\0\xffright"),
    *coreutils("shuf", "sample-blank-lines", ("-n2",), stdin=b"\n\n\n\n"),
    *coreutils("shuf", "zero-count", ("--head-count=0",), stdin=b"one\ntwo\nthree"),
    *coreutils("shuf", "empty-file", ("-n", "1", "empty"),
               stdin=b"ignored\n", files=(("empty", b""),)),
    *coreutils("shuf", "long-dash-file", ("--", "-input"),
               files=(("-input", b"x" * (64 * 1024 + 1)),)),
    *coreutils("shuf", "nul-count-past-end", ("--zero-terminated", "-n", "5", "input"),
               files=(("input", b"a\nb\0a\nb\0a\nb"),)),
    *coreutils("shuf", "echo-option-operand", ("--echo", "--", "-n2")),
    *coreutils("shuf", "echo-empty-records", ("-e", "-z", "", "")),
    *coreutils("shuf", "echo-sample-duplicates", ("-n2", "-e", "a b", "a b", "a b")),
]
