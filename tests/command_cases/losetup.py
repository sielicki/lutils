# SPDX-License-Identifier: Apache-2.0
from corpus import Case


FILES = (("root/sys/block/loop10/loop/backing_file", b"/large disk\n"),
         ("root/sys/block/loop10/loop/offset", b"4096\n"),
         ("root/sys/block/loop2/loop/backing_file", b"/tmp/image\n"),
         ("root/sys/block/loop2/loop/offset", b"0\n"))
CASES = [
    Case("behavior", "losetup", "all", ("--sysroot", "root", "-a"), files=FILES,
         dirs=("root/sys/block/loop1", "root/sys/block/sda"),
         expected=b"/dev/loop2: 0 /tmp/image\n/dev/loop10: 4096 /large disk\n"),
    Case("behavior", "losetup", "device", ("--sysroot", "root", "/dev/loop10"),
         files=FILES, expected=b"/dev/loop10: 4096 /large disk\n"),
]
