# SPDX-License-Identifier: Apache-2.0
from corpus import Case


CASES = [
    Case("behavior", "selinuxenabled", "permissive", ("--sysroot", "root"),
         files=(("root/sys/fs/selinux/enforce", b"0"),), expected=b""),
    Case("behavior", "selinuxenabled", "legacy", ("--sysroot", "root"),
         files=(("root/selinux/enforce", b"1"),), expected=b""),
]
