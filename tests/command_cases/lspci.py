# SPDX-License-Identifier: Apache-2.0
from corpus import Case


DEVICE = "root/sys/bus/pci/devices/0000:03:12.1/"
FILES = tuple((DEVICE + key, value) for key, value in [
    ("class", b"0x010802\n"), ("vendor", b"0xABCD\n"), ("device", b"0x0042\n"),
    ("subsystem_vendor", b"0x1234\n"), ("subsystem_device", b"0x88ff\n"),
])
CASES = [
    Case("behavior", "lspci", "numeric", ("--sysroot", "root", "-n"),
         files=FILES, expected=b"03:12.1 Class 0108: abcd:0042\n"),
    Case("behavior", "lspci", "machine-driver", ("--sysroot", "root", "-mk"),
         files=FILES, dirs=(DEVICE + "nvme",), links=((DEVICE + "driver", "nvme"),),
         expected=b'03:12.1 "Class 0108" "abcd" "0042" "1234" "88ff" "nvme"\n'),
]
