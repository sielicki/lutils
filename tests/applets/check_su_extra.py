# SPDX-License-Identifier: Apache-2.0
"""Exercise su's long command option without switching accounts."""

import os
import pwd
import subprocess
import sys


def su(*args):
    return subprocess.run(
        [sys.argv[1], "su", *args], stdin=subprocess.DEVNULL,
        capture_output=True, timeout=5,
    )


user = pwd.getpwuid(os.getuid()).pw_name
command = "printf '%s' 'value=two words'; exit 7"
for option in (["--command", command], ["--command=" + command]):
    for args in ([user, *option], [*option, user]):
        result = su(*args)
        assert (result.returncode, result.stdout, result.stderr) == (7, b"value=two words", b""), result

assert su(user, "--command").returncode == 1
refused = su("--command=printf forbidden", "no-such-account-lutils")
assert refused.returncode == 1 and not refused.stdout, refused
assert b"only the current account is supported" in refused.stderr, refused
