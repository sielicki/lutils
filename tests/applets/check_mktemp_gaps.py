# SPDX-License-Identifier: Apache-2.0
"""Compare mktemp template diagnostics with GNU in both corpus locales."""

import os
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    for locale in ("C", "C.UTF-8"):
        env = {**os.environ, "LC_ALL": locale, "TMPDIR": work}
        for args in (
            ("invalid-template",),
            ("-d", "short.XX.txt"),
            ("dir.XXX/file",),
            ("missing/file.XXX",),
            ("-d", "missing/dir.XXX"),
        ):
            expected = subprocess.run(
                ["mktemp", *args], cwd=work, env=env, capture_output=True, timeout=10
            )
            actual = subprocess.run(
                [sys.argv[1], "mktemp", *args], cwd=work, env=env,
                capture_output=True, timeout=10,
            )
            case = (locale, actual, expected)
            assert actual.returncode == expected.returncode == 1, case
            assert actual.stdout == expected.stdout == b"", case
            assert actual.stderr == expected.stderr, case
            assert not os.listdir(work), case
