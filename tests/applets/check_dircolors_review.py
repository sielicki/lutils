# SPDX-License-Identifier: Apache-2.0
"""Compare terminal-dependent color selection with GNU dircolors."""

import subprocess
import sys


def compare(args, env, data=b""):
    def run(command):
        result = subprocess.run(
            [*command, *args], env={"LC_ALL": "C", **env}, input=data,
            capture_output=True, timeout=5,
        )
        return result.returncode, result.stdout, result.stderr

    expected = run(["/usr/bin/dircolors"])
    actual = run([sys.argv[1], "dircolors"])
    if actual != expected:
        raise AssertionError(f"{args} {env}: {actual!r} != {expected!r}")


for environment in ({}, {"TERM": "", "COLORTERM": ""}, {"TERM": "dumb"}):
    compare(["-b"], environment)
    compare(["-c"], environment)

rules = b"""FILE 37
TERM xterm*
COLORTERM ?*
DIR 34
TERM none
LINK 36
TERM *color*
.txt 33
"""
for environment in ({}, {"TERM": "dumb"}, {"TERM": "xterm-256color"},
                    {"TERM": "dumb", "COLORTERM": "truecolor"}):
    compare(["-b", "-"], environment, rules)
