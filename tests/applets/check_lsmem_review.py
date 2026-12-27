# SPDX-License-Identifier: Apache-2.0
"""Compare merged RANGE output with util-linux on the same host."""

from pathlib import Path
import subprocess
import sys


def run(*cmd):
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
    assert result.returncode == 0 and not result.stderr, (cmd, result)
    return result.stdout


for args in [("--output", "RANGE"), ("-n", "-o", "RANGE")]:
    table, summary = run("lsmem", *args).split("\n\n")
    # Ubuntu 24.04 uses narrower labels and lacks the optional memmap line.
    # Match the layout of util-linux 2.42 in the project's pinned Nix shell.
    fields = [line.rsplit(maxsplit=1) for line in summary.splitlines()]
    if len(fields) == 3:
        try:
            mode = Path("/sys/module/memory_hotplug/parameters/memmap_on_memory").read_text().strip()
        except OSError:
            mode = ""
        names = {"Y": "yes", "N": "no", "force": "force"}
        if mode in names:
            fields.append(["Memmap on memory parameter:", names[mode]])
    expected = table + "\n\n" + "".join(f"{key:<32} {value:>5}\n" for key, value in fields)
    actual = run(sys.argv[1], "lsmem", *args)
    assert actual == expected, (args, actual, expected)
