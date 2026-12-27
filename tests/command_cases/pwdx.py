# SPDX-License-Identifier: Apache-2.0
"""Select only the live test harness and impossible PIDs."""

import os

from corpus import Case

PID = str(os.getpid())
PROC = f"/proc/{PID}"

CASES = [
    Case("behavior", "pwdx", name, args, reference="procps")
    for name, args in (
        ("harness", (PID,)),
        ("proc-path", (PROC,)),
        ("both-forms", (PID, PROC)),
        ("missing-first", ("999999999", PID)),
        ("missing-last", (PID, "999999999")),
    )
]
