# SPDX-License-Identifier: Apache-2.0
from corpus import Case


CASES = [
    # BusyBox always scans the live system. The focused check holds a known
    # file descriptor open and verifies its complete record in both modes.
    Case("behavior", "lsof", "vanished-pid", ("-p", "99999999"), expected=b""),
]
