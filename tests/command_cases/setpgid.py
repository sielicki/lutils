# SPDX-License-Identifier: Apache-2.0
"""Observe a short-lived child's status, streams and private working directory."""

from corpus import Case

CASES = [
    Case("behavior", "setpgid", "process-group-leader",
         ("python3", "-c", "import os; print(os.getpgrp() == os.getpid())"),
         reference="util-linux"),
    Case("behavior", "setpgid", "exit-code", ("sh", "-c", "exit 23"),
         reference="util-linux"),
    Case("behavior", "setpgid", "file-output", ("sh", "-c", "printf data > out"),
         reference="util-linux"),
    Case("behavior", "setpgid", "binary-stdin", ("cat",), stdin=b"a\x00b\xffc",
         reference="util-linux"),
    Case("behavior", "setpgid", "preserve-arguments",
         ("sh", "-c", 'printf "<%s>" "$@"', "child", "", "a b", "-c"),
         reference="util-linux"),
]
