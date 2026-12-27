# SPDX-License-Identifier: Apache-2.0
import gzip

from command_cases import busybox


CASES = [
    busybox("gzip", "binary-stdin", ("-dc",), stdin=gzip.compress(b"text\x00\xff\n", mtime=0)),
    busybox("gzip", "two-files", ("-dc", "a", "b"),
            files=(("a", gzip.compress(b"one", mtime=0)), ("b", gzip.compress(b"two", mtime=0)))),
]
