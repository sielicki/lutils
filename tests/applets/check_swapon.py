# SPDX-License-Identifier: Apache-2.0
"""Exercise the summary, empty table and refusal of activation options."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as root:
    swaps = Path(root, "proc/swaps")
    swaps.parent.mkdir()
    cmd = [sys.argv[1], "swapon", "--sysroot", root]
    header = "Filename Type Size Used Priority\n"
    swaps.write_text(header)
    p = subprocess.run(cmd, capture_output=True, timeout=5, check=True)
    assert not p.stdout and not p.stderr, p
    original = header + "/page\\040file file 2048 128 -1\n"
    swaps.write_text(original)
    p = subprocess.run([*cmd, "-s"], capture_output=True, text=True, timeout=5, check=True)
    assert p.stdout == ("Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority\n"
                        f"{'/page file':40}file\t\t2048\t\t128\t\t-1\n"), p
    assert not p.stderr, p
    for args in [["-a"], [str(swaps)], ["--show=UNSUPPORTED"]]:
        p = subprocess.run([*cmd, *args], capture_output=True, timeout=5)
        assert p.returncode == 1 and not p.stdout and p.stderr, p
    assert swaps.read_text() == original
