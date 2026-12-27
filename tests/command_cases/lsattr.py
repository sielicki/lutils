# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("lsattr", "file-modes", ("readonly", "writable"),
            files=(("readonly", b"data"), ("writable", b"unchanged")),
            modes=(("readonly", 0o400), ("writable", 0o640))),
    busybox("lsattr", "directory", ("-d", "folder"), dirs=("folder",),
            modes=(("folder", 0o750),)),
    busybox("lsattr", "contents", ("dir",),
            files=(("dir/leaf", b"visible"), ("dir/.hidden", b"hidden"))),
    busybox("lsattr", "continue", ("missing", "found"), files=(("found", b""),)),
]
