# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("ipcs", "limits", ("-l",)),
    busybox("ipcs", "queue-limits", ("-ql",)),
    busybox("ipcs", "combined-limits", ("-m", "-s", "-l")),
]
