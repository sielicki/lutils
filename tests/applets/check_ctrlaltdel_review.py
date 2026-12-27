# SPDX-License-Identifier: Apache-2.0
"""Check ctrlaltdel long options without providing any valid mode."""
import subprocess
import sys


def run(command, *args):
    result = subprocess.run([*command, *args], capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


reference = ["ctrlaltdel"]
applet = [sys.argv[1], "ctrlaltdel"]

# Help and version text identify the implementation. Compare each with its own
# full spelling and verify that parsing exits before the next option.
for command in (reference, applet):
    for option in ("--help", "--version"):
        expected = run(command, option)
        assert expected[0] == 0 and expected[1] and not expected[2], expected
        for size in range(3, len(option)):
            args = ("invalid-mode", option[:size], "--bogus")
            actual = run(command, *args)
            assert actual == expected, (command, args, expected, actual)

for option in ("--help=", "--h=value", "--version=value", "--ver=", "--=x", "--helpx"):
    expected = run(reference, option, "--help")
    actual = run(applet, option, "--help")
    assert expected[0] == 1 and actual == expected, (option, expected, actual)
