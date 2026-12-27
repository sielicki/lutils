# SPDX-License-Identifier: Apache-2.0
from corpus import Case


FILES = (("root/sys/fs/selinux/booleans/b", b"0 0"),
         ("root/sys/fs/selinux/booleans/a", b"1 0\n"))
CASES = [
    Case("behavior", "getsebool", "named", ("--sysroot", "root", "b", "a"),
         files=FILES, expected=b"b --> off\na --> on pending: off\n"),
    Case("behavior", "getsebool", "sorted", ("--sysroot", "root", "-a"),
         files=FILES, expected=b"a --> on pending: off\nb --> off\n"),
    Case("behavior", "getsebool", "empty", ("--sysroot", "root", "-a"),
         dirs=("root/selinux/booleans",), expected=b"No booleans\n"),
]
