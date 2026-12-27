# SPDX-License-Identifier: Apache-2.0
"""Preserve the caller's environment while enforcing preauthenticated login."""
import os
import pwd
import subprocess
import sys


user = pwd.getpwuid(os.getuid()).pw_name
other = user + "-other"


def login(*args):
    return subprocess.run(
        [sys.argv[1], "login", *args],
        env=dict(os.environ, LUTILS_LOGIN_TEST="kept", USER=other, LOGNAME=other),
        input='printf "%s %s %s" "$LUTILS_LOGIN_TEST" "$USER" "$LOGNAME"\n',
        text=True,
        capture_output=True,
        timeout=5,
    )


for flags in (("-p", "-f"), ("-f", "-p"), ("-pf",), ("-fp",)):
    result = login(*flags, user)
    assert result.returncode == 0, (flags, result.stderr)
    assert result.stdout.endswith(f"kept {user} {user}"), (flags, result.stdout)

for args in (("-p", user), ("-p", "-f"), ("-pf", other), ("-p", "-f", user, other)):
    result = login(*args)
    assert result.returncode == 1, (args, result)
    assert not result.stdout, (args, result.stdout)
