# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("run-parts", "empty", ("parts",), dirs=("parts",)),
    busybox("run-parts", "test", ("--test", "parts"),
            files=(("parts/ok", b""), ("parts/also.ok", b""), ("parts/plain", b""),
                   ("parts/.hidden", b""), ("parts/bad name", b"")),
            modes=(("parts/ok", 0o755), ("parts/also.ok", 0o755),
                   ("parts/.hidden", 0o755), ("parts/bad name", 0o755))),
    busybox("run-parts", "pass-arguments", ("-a", "one two", "-a", "more", "parts"),
            files=(("parts/z", b"#!/bin/sh\necho last\n"),
                   ("parts/a", b'#!/bin/sh\nprintf "<%s>" "$@"\n')),
            modes=(("parts/z", 0o755), ("parts/a", 0o755))),
]
