# SPDX-License-Identifier: Apache-2.0
"""Compare whole-line C-locale month sorting with GNU sort."""

import subprocess
import sys


def run(command, args, data):
    result = subprocess.run(
        [*command, *args], input=data, capture_output=True, timeout=5,
    )
    return result.returncode, result.stdout, result.stderr


months = (
    b"December\nNOV\noct\n Sep\nAug\n\tJuLy\nJun\nMay\nAPR\nmar\nFeB\njan\n"
    b"unknown\n\nJa\n\xffFeb\nJAN2\n  \tJan1\nMay\xff\n  "
)
for args, data in [
    (["-M"], months),
    (["--month-sort", "-r"], months),
    (["-Mfs"], months),
    (["-Mru"], months),
    (["-Mz"], b"dec\0Jan\ntext\0oct\0X\0"),
    (["-MC"], b"unknown\njan\nFEB\n"),
    (["-MC"], b"dec\napr\n"),
    (["-Mcu"], b"Jan 1\njanuary 2\n"),
    (["-nM"], b""),
    (["-Mdi"], b""),
    (["-i", "--month-sort"], b""),
    (["--month-sort=bad"], b""),
]:
    expected = run(["sort"], args, data)
    actual = run([sys.argv[1], "sort"], args, data)
    assert actual == expected, (args, actual, expected)
