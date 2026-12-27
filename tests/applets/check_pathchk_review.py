# SPDX-License-Identifier: Apache-2.0
"""Compare portable path limits and diagnostic priority with GNU pathchk."""

import os
import subprocess
import sys


def run(command, locale):
    result = subprocess.run(command, env={**os.environ, "LC_ALL": locale},
                            capture_output=True, timeout=10)
    return result.returncode, result.stdout, result.stderr


component = "a" * 14
long_component = component + "b"
path = "a/" * 127 + "b"
for locale in ("C", "C.UTF-8"):
    for args in (
        ["-p", "bin/" + component, path],
        ["-p", "dir//" + long_component + "/end", "ok", long_component],
        ["-p", path + "c"],
        ["-p", ""],
        ["-p", long_component + "/bad name"],
        ["--portability", long_component + "/-bad"],
    ):
        expected = run(["pathchk", *args], locale)
        actual = run([sys.argv[1], "pathchk", *args], locale)
        if actual != expected:
            raise AssertionError((locale, args, expected, actual))
