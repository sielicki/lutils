# SPDX-License-Identifier: Apache-2.0
"""Check hugetop option errors before any huge page data is printed."""
from pathlib import Path
import shutil
import subprocess
import sys


def run(command, *args):
    result = subprocess.run([*command, *args], capture_output=True, text=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


applet = [sys.argv[1], "hugetop"]
reference = shutil.which("hugetop")  # Older procps packages predate hugetop.
code, usage, err = run(applet, "--help")
assert code == 0 and not err and "hugetop [options]" in usage
assert run(applet, "-oh") == (0, usage, "")

for args, message in [
    (["--invalid-option"], "unrecognized option '--invalid-option'"),
    (["-onx"], "invalid option -- 'x'"),
    (["--once=1"], "option '--once' doesn't allow an argument"),
    (["-od"], "option requires an argument -- 'd'"),
    (["--delay"], "option '--delay' requires an argument"),
]:
    actual = run(applet, *args)
    assert actual == (1, "", f"hugetop: {message}\n{usage}"), (args, actual)
    if reference:
        assert actual == run(["hugetop"], *args), (args, actual)

for args, message in [
    (["-od0"], "delay must be positive integer"),
    (["-o", "--delay", "-2"], "delay must be positive integer"),
    (["--delay=1x"], "illegal delay: '1x'"),
    (["-d", "--help"], "illegal delay: '--help'"),
    (["--delay=9223372036854775808"],
     "illegal delay: '9223372036854775808': Numerical result out of range"),
]:
    actual = run(applet, *args)
    assert actual == (1, "", f"hugetop: {message}\n"), (args, actual)
    if reference:
        assert actual == run(["hugetop"], *args), (args, actual)

mem = Path("/proc/meminfo").read_text().splitlines()
size = int(next(line.split()[1] for line in mem if line.startswith("Hugepagesize:")))
for args in [["-oHd60"], ["--once", "--human", "--delay=60", "--", "--invalid"]]:
    code, output, err = run(applet, *args)
    assert code == 0 and not err, (args, err)
    lines = output.splitlines()
    assert sum(line.startswith("HugePages_Total:") for line in lines) == 1
    _, n, unit = next(line.split() for line in lines if line.startswith("Hugepagesize:"))
    assert int(n) * {"KiB": 1, "MiB": 1024, "GiB": 1024**2}[unit] == size
