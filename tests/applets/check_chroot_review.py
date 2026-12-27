# SPDX-License-Identifier: Apache-2.0
"""Compare failed root changes with GNU chroot without entering any root."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    marker = Path(work, "forbidden")
    for locale in ("C", "C.UTF-8"):
        for args in (["missing-root", "touch", marker],
                     ["--", "-missing root", "touch", marker],
                     ["absent", "--"]):
            results = []
            for command in (["chroot"], [sys.argv[1], "chroot"]):
                run = subprocess.run(
                    [*command, *args], cwd=work, env={**os.environ, "LC_ALL": locale},
                    capture_output=True, timeout=5,
                )
                assert not marker.exists(), run.args
                assert run.returncode == 125, run
                results.append((run.stdout, run.stderr))
            assert results[0] == results[1], (locale, args, results)
