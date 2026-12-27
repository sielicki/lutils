# SPDX-License-Identifier: Apache-2.0
"""Check newgrp's distinction between malformed and missing group names."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import uuid


def run(*args):
    result = subprocess.run(args, input=b"echo unexpected-shell\nexit 37\n",
                            capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


missing = "lu-" + uuid.uuid4().hex[:28]
with tempfile.TemporaryDirectory() as directory:
    # Run a private copy of Shadow without the system binary's set-id bits.
    reference = Path(directory) / "newgrp"
    shutil.copyfile("/usr/bin/newgrp", reference)
    reference.chmod(0o700)
    for group in (missing, missing + "$"):
        expected = run(reference, group)
        assert expected == (1, b"", f"newgrp: group '{group}' does not exist\n".encode()), expected
        actual = run(sys.argv[1], "newgrp", group)
        assert actual == expected, (group, actual, expected)

# Older system copies of Shadow lack the pinned version's syntax checks.
for group in ("", ".", "..", "12345678901234567890", "$", "a$b", "bad:name",
              "bad\nname", missing + "xx"):
    actual = run(sys.argv[1], "newgrp", group)
    assert actual == (1, b"", b"newgrp: provided group is not a valid group name\n"), (group, actual)
