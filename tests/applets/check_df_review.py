# SPDX-License-Identifier: Apache-2.0
"""Check df diagnostics, exit status and header placement on failed lookups."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(cwd, locale, *args, valid=()):
    options = dict(cwd=cwd, env={**os.environ, "LC_ALL": locale, "LANGUAGE": ""},
                   capture_output=True, timeout=5)
    expected = subprocess.run(["df", *args], **options)
    actual = subprocess.run([sys.argv[1], "df", *args], **options)
    assert actual.returncode == expected.returncode == 1, (actual, expected)
    assert actual.stderr == expected.stderr, (actual, expected)
    if not valid:
        assert actual.stdout == expected.stdout == b"", (actual, expected)
        return

    # The applet uses its own columns and free space can change between calls.
    header, *rows = actual.stdout.splitlines()
    assert header == b"1K-blocks Used Available Use% File", actual
    assert tuple(row.split()[-1] for row in rows) == valid, actual


with tempfile.TemporaryDirectory() as work:
    Path(work, "present").touch()
    Path(work, "-file").touch()
    for locale in ("C", "C.UTF-8"):
        check(work, locale, "missing-path")
        check(work, locale, "missing", "also-missing")
        check(work, locale, "-k", "--", "missing", "present", "absent", "-file",
              valid=(b"present", b"-file"))
