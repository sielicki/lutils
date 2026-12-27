# SPDX-License-Identifier: Apache-2.0
"""Check su command parsing without invoking a privileged su binary."""

import os
import pwd
import subprocess
import sys


def run(*args):
    result = subprocess.run(
        args, stdin=subprocess.DEVNULL, capture_output=True, timeout=5,
    )
    return result.returncode, result.stdout, result.stderr


account = pwd.getpwuid(os.getuid())
user = account.pw_name
su = [sys.argv[1], "su"]
command = "printf '%s' 'a=b c'; exit 9"
expected = run(account.pw_shell or "/bin/sh", "-c", command)
assert expected == (9, b"a=b c", b""), expected
for args in (
    [user, "-c" + command],
    ["-c" + command, user],
    ["-c", command, "--", user],
    ["--command=" + command, "--", user],
):
    actual = run(*su, *args)
    assert actual == expected, (args, actual)

for args, message in (
    (["-c"], b"missing value for -c"),
    ([user, "--command"], b"missing value for --command"),
    (["-c" + command], b"expected exactly one user"),
    (["", "-c", command], b"expected a user name"),
    (["-"], b"expected a user name"),
    ([user, "--", "-c", command], b"expected exactly one user"),
    ([user, "-c", command, "--command="], b"expected at most one command"),
    (["--bad-option"], b"unsupported option: '--bad-option'"),
    (["-c" + command, "--", "no-such-account-lutils"], b"only the current account is supported"),
):
    actual = run(*su, *args)
    assert actual == (1, b"", b"su: " + message + b"\n"), (args, actual)
