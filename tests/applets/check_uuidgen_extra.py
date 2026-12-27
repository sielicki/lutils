# SPDX-License-Identifier: Apache-2.0
"""Check uuidgen's predefined version 3 namespace aliases."""

import subprocess
import sys
import uuid


def run(*args):
    return subprocess.run(
        [sys.argv[1], "uuidgen", *args], capture_output=True, timeout=10
    )


name = "https://example.org/path"
for alias, namespace in (
    ("@dns", uuid.NAMESPACE_DNS),
    ("@url", uuid.NAMESPACE_URL),
    ("@oid", uuid.NAMESPACE_OID),
    ("@x500", uuid.NAMESPACE_X500),
    ("@x.500", uuid.NAMESPACE_X500),
):
    expected = f"{uuid.uuid3(namespace, name)}\n".encode()
    for args in (
        ("-n", alias, "-N", name, "-m"),
        ("--namespace", alias, "--name", name, "--md5"),
    ):
        result = run(*args)
        assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result

result = run("-n", "@unknown", "-N", name, "-m")
assert result.returncode == 1 and not result.stdout and b"@unknown" in result.stderr, result
