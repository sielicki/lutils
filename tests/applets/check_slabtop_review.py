# SPDX-License-Identifier: Apache-2.0
"""Exercise numeric slabtop sort keys without reading the host's slabinfo."""

from pathlib import Path
import subprocess
import sys
import tempfile


def snapshot(path, *options):
    result = subprocess.run(
        [sys.argv[1], "slabtop", "--file", path, *options],
        capture_output=True, text=True, timeout=10,
    )
    assert result.returncode == 0 and not result.stderr, (options, result)
    return result.stdout.splitlines()


with tempfile.TemporaryDirectory() as directory:
    slab = Path(directory) / "slabinfo"
    slab.write_text("slabinfo - version: 2.1\n"
                    "# name <active_objs> <num_objs> <objsize> <objperslab> <pagesperslab>\n"
                    "beta 11 12 8 512 1\n"
                    "zinc 2 20 256 16 1\n"
                    "alpha 3 9 512 8 1\n")
    header = "NAME ACTIVE OBJS OBJ_BYTES TOTAL_BYTES"
    beta = "beta 11 12 8 96"
    zinc = "zinc 2 20 256 5120"
    alpha = "alpha 3 9 512 4608"

    # Each numeric key gives a distinct order from names, bytes and the input.
    assert snapshot(slab, "-o", "-s", "a") == [header, beta, alpha, zinc]
    assert snapshot(slab, "--sort=o") == [header, zinc, beta, alpha]
    assert snapshot(slab, "-ss") == [header, alpha, zinc, beta]
    assert snapshot(slab, "-sn", "--sort", "A") == [header, beta, alpha, zinc]
