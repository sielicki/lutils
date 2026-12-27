# SPDX-License-Identifier: Apache-2.0
"""Compare GNU wc's total modes, alignment, and diagnostics."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(root, *args, data=b"", locale="C"):
    def run(command, executable):
        result = subprocess.run(
            [*command, *args], executable=executable, cwd=root, input=data,
            env={**os.environ, "LC_ALL": locale}, capture_output=True, timeout=10,
        )
        return result.returncode, result.stdout, result.stderr

    expected = run(["wc"], "/usr/bin/wc")
    actual = run([sys.argv[1], "wc"], sys.argv[1])
    if actual != expected:
        raise AssertionError((args, locale, expected, actual))


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    # Combined size needs two digits, even when the total and byte counts are hidden.
    (root / "short").write_bytes(b"a\n")
    (root / "long").write_bytes(b"one two\n")
    (root / "--total=only").write_bytes(b"literal\n")
    (root / "unicode").write_bytes("中\t🙂\n".encode())

    for mode in ("auto", "always", "only", "never"):
        option = f"--total={mode}"
        check(root, option, data=b"input words\n")
        check(root, option, "long")
        check(root, "-lw", "short", option, "long")
        check(root, "-l", option, "-", "short", data=b"a\nb\n")

    check(root, "--total=never", "--total", "al", "-l", "long")
    check(root, "--tot=o", "-lwmcL", "unicode", "long", locale="C.UTF-8")
    check(root, "--total=always", "--", "--total=only")
    check(root, "--total=only", "missing", "long")
    check(root, "--total=auto", "missing", "absent")
    check(root, "--total")
    check(root, "--total=a")
    check(root, "--total=invalid")
