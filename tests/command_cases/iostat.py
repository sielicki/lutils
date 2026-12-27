# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    # A missing device isolates the complete BusyBox headers from live counters.
    busybox("iostat", "block-header", ("-d", "no-such-disk")),
    busybox("iostat", "kilobyte-header", ("-dk", "/dev/no-such-disk")),
    busybox("iostat", "megabyte-header", ("-d", "-z", "-m", "no-such-disk")),
]
