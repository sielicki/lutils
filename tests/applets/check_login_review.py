# SPDX-License-Identifier: Apache-2.0
"""Check login option boundaries without starting a shell."""
import os
import pwd
import subprocess
import sys


def refused(*args):
    result = subprocess.run(
        [sys.argv[1], "login", *args], stdin=subprocess.DEVNULL,
        capture_output=True, text=True, timeout=5,
    )
    assert result.returncode == 1 and not result.stdout, result
    return result.stderr


for flags in (("-f",), ("-f", "-p"), ("-p", "-f"), ("-fp",), ("-pf",)):
    for operand in ((), ("",), ("--",), ("--", "")):
        assert refused(*flags, *operand) == "login: missing user name\n", (flags, operand)
    assert refused(*flags, "-x") == "login: unsupported option\n", flags

# The separator ends option parsing but never grants preauthentication.
other = pwd.getpwuid(os.getuid()).pw_name + "-other"
assert refused("-f", "--", "-" + other) == "login: only the current account is supported\n"
assert refused("-f", "--", other, other) == "login: expected a single user name\n"
assert "only preauthenticated" in refused("-p", "--", "-f", other)
