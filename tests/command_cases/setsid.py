# SPDX-License-Identifier: Apache-2.0
"""Observe a short-lived child's status, streams and private working directory."""

from corpus import Case

CASES = [
    Case("behavior", "setsid", "session-leader",
         ("python3", "-c", "import os; print(os.getsid(0) == os.getpid())"),
         reference="util-linux"),
    Case("behavior", "setsid", "exit-code", ("sh", "-c", "exit 23"),
         reference="util-linux"),
    Case("behavior", "setsid", "file-output", ("sh", "-c", "printf data > out"),
         reference="util-linux"),
    Case("behavior", "setsid", "binary-stdin", ("cat",), stdin=b"a\x00b\xffc",
         reference="util-linux"),
    Case("behavior", "setsid", "preserve-arguments",
         ("sh", "-c", 'printf "<%s>" "$@"', "child", "", "a b", "-c"),
         reference="util-linux"),
]
