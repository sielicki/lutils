# SPDX-License-Identifier: Apache-2.0
"""Observe a short-lived child's status, streams and private working directory."""

from corpus import Case

CASES = [
    Case("gnu", "stdbuf", "separate-streams",
         ("-o0", "-eL", "sh", "-c", "printf out; printf err >&2")),
    Case("gnu", "stdbuf", "exit-code", ("-oL", "sh", "-c", "exit 23")),
    Case("gnu", "stdbuf", "file-output", ("-oL", "sh", "-c", "printf data > out")),
    Case("gnu", "stdbuf", "binary-stdin", ("-oL", "cat",), stdin=b"a\x00b\xffc"),
    Case("gnu", "stdbuf", "preserve-arguments",
         ("-oL", "sh", "-c", 'printf "<%s>" "$@"', "child", "", "a b", "-c")),
]
