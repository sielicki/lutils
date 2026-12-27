# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    # Compare the stable prefix before the changing clock and percentages.
    busybox("mpstat", "system-heading", ("-u",), output_limit=24),
    busybox("mpstat", "out-of-range", ("-P", "99999999")),
    busybox("mpstat", "invalid-member", ("-P", "0,99999999")),
]
