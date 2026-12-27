# SPDX-License-Identifier: Apache-2.0
"""Observe a short-lived child's status, streams and private working directory."""

from corpus import Case

CASES = [
    Case("gnu", "nice", "current-value"),
    Case("gnu", "nice", "child-value", ("-n", "1", "nice")),
    Case("gnu", "nice", "exit-code", ("-n", "2", "sh", "-c", "exit 23")),
    Case("gnu", "nice", "file-output", ("-n", "2", "sh", "-c", "printf data > out")),
    Case("gnu", "nice", "binary-stdin", ("-n", "2", "cat",), stdin=b"a\x00b\xffc"),
    Case("gnu", "nice", "preserve-arguments",
         ("-n", "2", "sh", "-c", 'printf "<%s>" "$@"', "child", "", "a b", "-c")),
]
