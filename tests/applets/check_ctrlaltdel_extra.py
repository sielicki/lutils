# SPDX-License-Identifier: Apache-2.0
"""Check ctrlaltdel argument handling without requesting a kernel change."""
import subprocess
import sys


def run(*args):
    return subprocess.run(
        [sys.argv[1], "ctrlaltdel", *args], capture_output=True, text=True, timeout=5
    )


for short, long, marker in (("-h", "--help", "hard|soft"), ("-V", "--version", "ctrlaltdel")):
    reference = run(long)
    assert reference.returncode == 0 and marker in reference.stdout, reference
    for args in [(short,), ("invalid-mode", short), ("invalid-mode", long)]:
        result = run(*args)
        assert (result.returncode, result.stdout, result.stderr) == (0, reference.stdout, ""), result

hint = "Try 'ctrlaltdel --help' for more information.\n"
for args, error in [
    (["invalid-mode"], "unknown argument: invalid-mode\n"),
    (["-x"], "invalid option -- 'x'\n" + hint),
    (["--bogus", "--help"], "unrecognized option '--bogus'\n" + hint),
    (["--", "-h"], "expected hard or soft\n"),
]:
    result = run(*args)
    assert (result.returncode, result.stdout, result.stderr) == (1, "", "ctrlaltdel: " + error), result
