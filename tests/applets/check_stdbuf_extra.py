# SPDX-License-Identifier: Apache-2.0
"""Compare buffer sizes and invalid-mode statuses with GNU stdbuf."""

import subprocess
import sys


def run(command, options):
    return subprocess.run(
        [*command, *options, "printenv", "_STDBUF_I", "_STDBUF_O", "_STDBUF_E"],
        capture_output=True, timeout=5,
    )


for options in [
    ["-iK", "--output=kB", "-e", "KiB"],
    ["-i2kiB", "-o3MB", "--error=MiB"],
    # Override large valid modes before launch to avoid allocating large buffers.
    ["-i15EiB", "-o18EB", "-eP", "-i0", "-o0", "-e0"],
    ["-i0QB", "-o0Y", "-e0RiB"],
]:
    reference = run(["stdbuf"], options)
    result = run([sys.argv[1], "stdbuf"], options)
    assert result.returncode == reference.returncode == 0, (reference, result)
    assert result.stdout == reference.stdout and not result.stderr, (reference, result)

for mode in ["", "1b", "1m", "2Ki", "16EiB", "19EB", "Z"]:
    options = ["-i0", "--output=" + mode, "-e0"]
    reference = run(["stdbuf"], options)
    result = run([sys.argv[1], "stdbuf"], options)
    assert result.returncode == reference.returncode == 125, (reference, result)
    assert result.stderr and not result.stdout, result
