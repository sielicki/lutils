# SPDX-License-Identifier: Apache-2.0
"""Compare option errors and read-only type filters with util-linux mount."""
import subprocess
import sys


def run(command, args):
    result = subprocess.run([*command, *args], capture_output=True, timeout=15)
    return result.returncode, result.stdout, result.stderr


for args in [
    ["--invalid-option"], ["-Z"], ["-t"], ["--types"], ["-tproc", "--unknown"],
]:
    expected = run(["mount"], args)
    actual = run([sys.argv[1], "mount"], args)
    assert expected[0] == 1 and not expected[1] and expected[2], (args, expected)
    assert actual == expected, (args, actual, expected)


def listed_types(command, args):
    status, output, errors = run(command, args)
    assert status == 0 and not errors, (command, args, status, errors)
    # The kernel and libmount may format device paths and options differently.
    return [line.rsplit(b" type ", 1)[1].split()[0] for line in output.splitlines()]


for args in [
    ["-tPROC,sysfs"], ["--types=sysfs,proc"], ["-tproc", "--types", "sysfs", "--"],
    ["-t", "noproc,sysfs"], ["--types=proc,nosysfs,sysfs"], ["--types="],
]:
    expected = listed_types(["mount"], args)
    actual = listed_types([sys.argv[1], "mount"], args)
    assert actual == expected, (args, actual, expected)
