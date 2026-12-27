# SPDX-License-Identifier: Apache-2.0
"""Check su --session-command without invoking a privileged su."""

import os
import pwd
import shlex
import subprocess
import sys


def su(*args):
    result = subprocess.run(
        [sys.argv[1], "su", *args], stdin=subprocess.DEVNULL,
        capture_output=True, text=True, timeout=5,
    )
    return result.returncode, result.stdout, result.stderr


user = pwd.getpwuid(os.getuid()).pw_name
probe = shlex.join([
    sys.executable, "-c",
    "import os; print(os.getsid(0), os.getuid(), os.geteuid(), os.getgid(), os.getegid()); "
    "raise SystemExit(7)",
])
ids = (os.getsid(0), os.getuid(), os.geteuid(), os.getgid(), os.getegid())
expected = (7, " ".join(map(str, ids)) + "\n", "")
for args in (
    ["--session-command", probe, "--", user],
    [user, "--session-command=" + probe],
):
    actual = su(*args)
    assert actual == expected, (args, actual)

for args, message in (
    ([user, "--session-command"], "missing value for --session-command"),
    (["--session-command=" + probe], "expected exactly one user"),
    ([user, "-c", probe, "--session-command="], "expected at most one command"),
    (["--session-command", probe, "no-such-account-lutils"], "only the current account is supported"),
):
    actual = su(*args)
    assert actual == (1, "", f"su: {message}\n"), (args, actual)
