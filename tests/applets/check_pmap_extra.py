# SPDX-License-Identifier: Apache-2.0
"""Check per-process totals and quiet mode against pmap's own snapshot."""
import re
import subprocess
import sys


def pmap(*args, code=0):
    result = subprocess.run([sys.argv[1], "pmap", *args], capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout.splitlines()


lines = pmap("self", "self")
headers = [i for i, line in enumerate(lines) if re.match(r"^\d+: ", line)]
assert len(headers) == 2 and headers[0] == 0, headers
for start, stop in zip(headers, [headers[1], len(lines)]):
    total = 0
    for line in lines[start + 1:stop - 1]:
        lo, hi = line.split()[0].split("-")
        total += int(hi, 16) - int(lo, 16)
    assert total > 0
    assert lines[stop - 1].split() == ["total", f"{total // 1024}K"]

for flag in ("-q", "--quiet"):
    header, *maps = pmap(flag, "self")
    assert re.match(r"^\d+: ", header), header
    assert any("[stack]" in line for line in maps)
    assert all(re.match(r"^[0-9a-f]+-[0-9a-f]+ ", line) for line in maps)
    assert pmap(flag, code=1) == []
