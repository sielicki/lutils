# SPDX-License-Identifier: Apache-2.0
from corpus import Case


CASES = [
    Case("behavior", "getenforce", "disabled", ("--sysroot", "root"), dirs=("root",),
         expected=b"Disabled\n"),
    Case("behavior", "getenforce", "permissive", ("--sysroot", "root"),
         files=(("root/sys/fs/selinux/enforce", b"0"),), expected=b"Permissive\n"),
    Case("behavior", "getenforce", "legacy", ("--sysroot", "root"),
         files=(("root/selinux/enforce", b"1\n"),), expected=b"Enforcing\n"),
]
