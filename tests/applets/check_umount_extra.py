# SPDX-License-Identifier: Apache-2.0
"""Exercise umount argument handling without targeting a mounted filesystem."""

import subprocess
import sys
import tempfile


def check(*args, error=None):
    result = subprocess.run(
        [sys.argv[1], "umount", *args], cwd=tmp, capture_output=True, timeout=5
    )
    assert result.returncode == (1 if error else 0), (args, result)
    assert not result.stdout, (args, result)
    if error:
        assert error in result.stderr, (args, result)
    else:
        assert not result.stderr, (args, result)


with tempfile.TemporaryDirectory() as tmp:
    check("--fake", "absent")
    check("absent", "--fake")
    check("--fake", "--", "-target")
    check("--fake", error=b"expected one mountpoint")
    check("--fake", "one", "two", error=b"expected one mountpoint")
    check("--fake", "-f", "absent", error=b"unsupported option")
