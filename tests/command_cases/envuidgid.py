# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("envuidgid", "account", ("root", "printenv", "UID", "GID")),
    busybox("envuidgid", "numeric-user", ("2000000000", "printenv", "UID", "GID")),
    busybox("envuidgid", "explicit-group", ("root:1234", "printenv", "GID", "UID")),
    busybox("envuidgid", "named-group", ("1234:root", "printenv", "UID", "GID")),
    busybox("envuidgid", "unknown-user", ("lutils-nonexistent-user", "true")),
    busybox("envuidgid", "unknown-group", ("root:lutils-nonexistent-group", "true")),
]
