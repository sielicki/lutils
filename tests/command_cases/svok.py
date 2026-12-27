# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("svok", "not-running", ("./svc",), dirs=("svc",)),
    busybox("svok", "control-open", ("svc/",), files=(("svc/supervise/ok", b"keep"),)),
]
