# SPDX-License-Identifier: Apache-2.0
from corpus import Case


CASES = [
    Case("behavior", "sestatus", "disabled", ("--sysroot", "root"), dirs=("root",),
         expected=b"SELinux status:                 disabled\n"),
    Case("behavior", "sestatus", "active", ("--sysroot", "root"),
         files=(("root/sys/fs/selinux/enforce", b"1"),
                ("root/sys/fs/selinux/policyvers", b"33\n"),
                ("root/etc/selinux/config", b"# SELINUX=disabled\nSELINUX=permissive\n"
                                            b"SELINUXTYPE=targeted # policy\n")),
         expected=(b"SELinux status:                 enabled\n"
                   b"SELinuxfs mount:                /sys/fs/selinux\n"
                   b"Current mode:                   enforcing\n"
                   b"Mode from config file:          permissive\n"
                   b"Policy version:                 33\n"
                   b"Policy from config file:        targeted\n")),
]
