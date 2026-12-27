# SPDX-License-Identifier: Apache-2.0
"""Check the current account's login environment with and without -p."""

import os
import pwd
import subprocess
import sys


account = pwd.getpwuid(os.getuid())
env = dict(
    os.environ, USER="wrong", LOGNAME="wrong", HOME="/nonexistent", SHELL="/bin/false",
    TERM="xterm-256color", BASH_ENV="/dev/null", ENV="/dev/null", LUTILS_LOGIN_MARK="kept",
)
probe = (
    'printf "%s\\n" "$USER" "$LOGNAME" "$HOME" "$SHELL" "$TERM" '
    '"${BASH_ENV-unset}" "${ENV-unset}" "${LUTILS_LOGIN_MARK-unset}"\n'
)
identity = [
    account.pw_name, account.pw_name, account.pw_dir, account.pw_shell or "/bin/sh",
    env["TERM"],
]

for flags, inherited in (
    (["-f"], ["unset", "unset", "unset"]),
    (["-pf"], ["/dev/null", "/dev/null", "kept"]),
):
    result = subprocess.run(
        [sys.argv[1], "login", *flags, "--", account.pw_name],
        input=probe, env=env, capture_output=True, text=True, timeout=5,
    )
    assert result.returncode == 0, (flags, result.stderr)
    expected = identity + inherited
    assert result.stdout.splitlines()[-len(expected):] == expected, (flags, result)
