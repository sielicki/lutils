# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("flock", "child-args", ("lock", "/bin/sh", "-c", 'printf "%s" "$1"', "_", "--help")),
    busybox("flock", "exit-status", ("-x", "lock", "-c", "exit 7")),
    busybox("flock", "existing", ("-sn", "lock", "/bin/sh", "-c", "printf ok"),
            files=(("lock", b"unchanged"),)),
]
