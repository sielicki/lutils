# SPDX-License-Identifier: Apache-2.0
"""Compare GNU wc's optional word separators in the byte and UTF-8 scans."""

import os
import subprocess
import sys


def check(locale, posix, data):
    env = {**os.environ, "LC_ALL": locale}
    if posix is None:
        env.pop("POSIXLY_CORRECT", None)
    else:
        env["POSIXLY_CORRECT"] = posix

    for args in (["-w"], [], ["-lwmcL"]):
        def run(command):
            result = subprocess.run([*command, *args], input=data, env=env,
                                    capture_output=True, timeout=10, check=True)
            return result.stdout, result.stderr

        expected = run(["/usr/bin/wc"])
        actual = run([sys.argv[1], "wc"])
        if actual != expected:
            raise AssertionError((locale, posix, args, data, expected, actual))


# The em space remains a separator in both modes.
for posix in (None, "", "1"):
    check("C.UTF-8", posix, "a\u00a0b\u2007c\u202fd\u2060e\u2003f\n".encode())
check("C", "1", b"a\xa0b c\n")
