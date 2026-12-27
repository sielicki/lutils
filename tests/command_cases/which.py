# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("which", "path", ("sh",)),
    busybox("which", "all", ("-a", "sh")),
    busybox("which", "mixed", ("./plain", "./alias", "./bin", "./missing"),
            files=(("plain", b"data"), ("bin/tool", b"#!/bin/sh\n")),
            modes=(("plain", 0o644), ("bin/tool", 0o755)), links=(("alias", "bin/tool"),)),
    busybox("which", "missing", ("lutils-test-nonexistent-command-81fb",)),
]
