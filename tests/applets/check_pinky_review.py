# SPDX-License-Identifier: Apache-2.0
"""Compare short pinky with GNU without printing real session data."""
import os
import subprocess
import sys


def run(*args, locale):
    env = {**os.environ, "LC_ALL": locale, "LANGUAGE": ""}
    p = subprocess.run(args, capture_output=True, timeout=5, env=env)
    return p.returncode, p.stdout, p.stderr


# Longer than the Linux utmp login field, so no real session can match.
missing = "lutils-missing-login-" + "x" * 32
for locale in ("C", "C.UTF-8"):
    for args in [
        ("-s", missing),
        (missing, "-s", "--", "-l"),
        ("-ls", missing),
        ("-sf", missing),
        ("-sw", missing),
        ("-si", missing),
        ("-sq", missing),
        ("-s", missing, "-z"),
    ]:
        expected = run("pinky", *args, locale=locale)
        actual = run(sys.argv[1], "pinky", *args, locale=locale)
        assert actual == expected, (locale, args)
