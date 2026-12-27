# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("findfs", "device", ("/dev/null",)),
    busybox("findfs", "unchecked-device", ("/dev/lutils-inaccessible-device",)),
    busybox("findfs", "unknown-uuid", ("UUID=00000000-0000-0000-0000-000000000000",)),
    busybox("findfs", "unknown-label", ("LABEL=lutils absent",)),
    busybox("findfs", "embedded-slash", ("LABEL=../../null",)),
]
