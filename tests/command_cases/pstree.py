# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    # Above Linux's maximum PID. A vanished subtree is an empty success.
    busybox("pstree", "missing-root", ("99999999",)),
    busybox("pstree", "missing-root-pids", ("-p", "99999999")),
]
