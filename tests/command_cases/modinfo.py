# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


MODULE = (b"\x7fELF\x02\x01\x01" + bytes(57) + b"license=GPL\0description=ethernet\0"
          b"alias=pci:123\0author=maintainer\0alias=pci:456\0parm=debug:log=1\0")
FILES = (("sample.ko", MODULE),)
CASES = [
    busybox("modinfo", "all-fields", ("sample.ko",), files=FILES),
    busybox("modinfo", "repeated", ("-0", "-F", "alias", "sample.ko"), files=FILES),
    busybox("modinfo", "shortcut", ("-p", "sample.ko"), files=FILES),
    busybox("modinfo", "missing-field", ("-F", "version", "sample.ko"), files=FILES),
]
