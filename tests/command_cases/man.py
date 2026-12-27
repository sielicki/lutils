# SPDX-License-Identifier: Apache-2.0
import gzip

from command_cases import busybox


CASES = [
    busybox("man", "path", ("-w", "docs/example.3"), files=(("docs/example.3", b"Manual"),)),
    busybox("man", "compressed", ("-w", "./sample.1"),
            files=(("sample.1.gz", gzip.compress(b"Example", mtime=0)),)),
    busybox("man", "absent", ("-w", "./no-such-page.5")),
]
