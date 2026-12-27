# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("kbd_mode", "missing", ("-C", "missing")),
    busybox("kbd_mode", "not-a-tty", ("-C", "fixture"), files=(("fixture", b"unchanged"),)),
]
