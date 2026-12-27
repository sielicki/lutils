# SPDX-License-Identifier: Apache-2.0
"""Check slabtop sorting against a saved snapshot without requiring privileges."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args, code=0):
    result = subprocess.run([sys.argv[1], "slabtop", *args], capture_output=True,
                            text=True, timeout=10)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout.splitlines()


with tempfile.TemporaryDirectory() as directory:
    slab = Path(directory) / "slabinfo"
    slab.write_text("slabinfo - version: 2.1\n"
                    "middle 2 4 16 12 1\n"
                    "zeta 3 4 128 10 1\n"
                    "alpha 1 2 8 12 1\n")
    header = "NAME ACTIVE OBJS OBJ_BYTES TOTAL_BYTES"
    alpha = "alpha 1 2 8 16"
    middle = "middle 2 4 16 64"
    zeta = "zeta 3 4 128 512"
    assert run("--file", slab) == [header, zeta, middle, alpha]
    expected = [header, alpha, middle, zeta]
    assert run("-o", "-s", "n", "--file", slab) == expected
    for flags in (("--sort", "n"), ("--sort=n",), ("-sn",)):
        assert run("--file", slab, *flags) == expected
    assert run("--file", slab, "-s", code=1) == []
    assert run("--file", slab, "--sort", "?", code=1) == []
