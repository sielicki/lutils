# SPDX-License-Identifier: Apache-2.0
"""Compare time-format parsing and saved-log output with util-linux."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=10)
    return result.returncode, result.stdout, result.stderr


def check(code, *args):
    expected = run("dmesg", *args)
    assert expected[0] == code, (args, expected)
    actual = run(sys.argv[1], "dmesg", *args)
    assert actual == expected, (args, expected, actual)


with tempfile.TemporaryDirectory() as directory:
    log = Path(directory) / "messages"
    log.write_bytes(b"<6>[    0.000012] boot [ok]\n<3>[   10.123456]  failure > detail\n")
    check(0, "--time-format=notime", "-F", log)
    check(0, "--time-format", "notime", "--file", log)
    check(0, "-F", log, "--time-format", "notime")
    check(1, "--time-format=invalid", "-F", log)
    check(1, "--file", log, "--time-format", "notime-extra")
    check(1, "--time-format=", "-F", log)

    # Invalid formats take precedence even when no input was selected.
    assert run(sys.argv[1], "dmesg", "--time-format=invalid") == run(
        "dmesg", "--time-format=invalid", "-F", log
    )
