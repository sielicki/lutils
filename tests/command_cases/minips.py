# SPDX-License-Identifier: Apache-2.0
from corpus import Case


CASES = [
    Case("behavior", "minips", "init-pid", ("-p", "1", "-o", "pid="), expected=b"1\n"),
]
