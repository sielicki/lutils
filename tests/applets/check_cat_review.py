# SPDX-License-Identifier: Apache-2.0
"""Compare cat's self-copy guard and subsequent operands with GNU cat."""

from pathlib import Path
import resource
import subprocess
import sys
import tempfile


def limit_output():
    # Bound file growth in the child even if the self-copy guard regresses.
    resource.setrlimit(resource.RLIMIT_FSIZE, (65536, 65536))


def run(command, args, initial, at_eof):
    target.write_bytes(initial)
    with target.open("rb") as src, target.open("ab") as dst:
        if at_eof:
            src.seek(0, 2)
        result = subprocess.run(
            [*command, *args], cwd=root, stdin=src, stdout=dst, stderr=subprocess.PIPE,
            preexec_fn=limit_output, timeout=5,
        )
    return result.returncode, result.stderr, target.read_bytes()


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    target = root / "output"
    target.touch()
    (root / "alias").hardlink_to(target)
    (root / "first").write_bytes(b"first\n")
    (root / "last").write_bytes(b"last\n")

    for args, initial, at_eof in [
        (["output"], b"original\n", False),
        (["-n", "first", "alias", "last"], b"original\n", False),
        ([], b"original\n", False),
        (["-", "last"], b"original\n", True),
        (["output", "last"], b"", False),
    ]:
        expected = run(["cat"], args, initial, at_eof)
        actual = run([sys.argv[1], "cat"], args, initial, at_eof)
        assert actual == expected, (args, actual, expected)
