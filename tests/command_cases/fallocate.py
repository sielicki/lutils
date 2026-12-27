# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("fallocate", "new-file", ("-l", "4096", "out")),
    busybox("fallocate", "offset", ("-o1KB", "-l1KiB", "out"),
            files=(("out", b"existing"),)),
    busybox("fallocate", "keep-tail", ("-l2", "out"), files=(("out", b"longer"),)),
]
