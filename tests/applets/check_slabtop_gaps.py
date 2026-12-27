# SPDX-License-Identifier: Apache-2.0
"""Check slabtop's slabinfo sort keys and option diagnostics."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args):
    result = subprocess.run([sys.argv[1], "slabtop", *args], capture_output=True,
                            text=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as directory:
    slab = Path(directory) / "slabinfo"
    slab.write_text("slabinfo - version: 2.1\n"
                    "amber 12 96 512 8 1 : tunables 0 0 0 : slabdata 4 12 0\n"
                    "birch 30 32 896 16 4 : tunables 0 0 0 : slabdata 2 2 0\n"
                    "cedar 60 140 320 20 2 : tunables 0 0 0 : slabdata 6 7 0\n"
                    "dune 16 20 8192 4 8 : tunables 0 0 0 : slabdata 5 5 0\n"
                    "empty 0 0 2048 2 1 : tunables 0 0 0 : slabdata 0 0 0\n")
    # Cache size ranks allocated pages, independent of the displayed object bytes.
    for args, expected in [
        (("-sb",), "cedar birch amber dune empty"),
        (("--sort=P",), "dune birch cedar amber empty"),
        (("-s", "l"), "amber cedar dune birch empty"),
        (("--sort", "v"), "cedar dune amber birch empty"),
        (("-sc",), "dune cedar amber birch empty"),
        (("-sn", "-su"), "birch dune cedar amber empty"),
    ]:
        code, output, error = run("--file", slab, *args)
        assert code == 0 and not error, (args, error)
        assert [row.split()[0] for row in output.splitlines()[1:]] == expected.split(), output
        assert "cedar 60 140 320 44800\n" in output

    slab.write_text("brief 1 2 8\n")
    short_output = "NAME ACTIVE OBJS OBJ_BYTES TOTAL_BYTES\nbrief 1 2 8 16\n"
    assert run("--file", slab, "-su") == (0, short_output, "")
    for arg in ("-sb", "-sc"):
        code, output, error = run("--file", slab, arg)
        assert code == 1 and not output and "missing slab" in error, (arg, error)

for arg in ("--invalid-option", "--not-an-option", "-s", "--sort"):
    ref = subprocess.run(["slabtop", arg], capture_output=True, text=True, timeout=5)
    code, output, error = run(arg)
    assert (code, output) == (ref.returncode, ref.stdout) == (1, "")
    # lutils documents its snapshot-only options in the usage text.
    assert error.splitlines()[0] == ref.stderr.splitlines()[0], (arg, error, ref.stderr)
    assert "Usage: slabtop" in error and "u cache utilization" in error

for arg, message in [("--file", "option '--file' requires an argument"),
                     ("-s?", "invalid sort key '?'")]:
    code, output, error = run(arg)
    assert (code, output) == (1, "") and error.startswith(f"slabtop: {message}\n"), error
