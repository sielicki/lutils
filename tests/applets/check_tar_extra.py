# SPDX-License-Identifier: Apache-2.0
"""Check directory member selection without extracting files to disk."""

import io
import subprocess
import sys
import tarfile


data = io.BytesIO()
with tarfile.open(fileobj=data, mode="w", format=tarfile.USTAR_FORMAT) as archive:
    directory = tarfile.TarInfo("docs/")
    directory.type = tarfile.DIRTYPE
    archive.addfile(directory)
    for name, content in [
        ("docs/intro", b"a\0"),
        ("docs-old/file", b"skip"),
        ("docs/sub/page", b"b"),
    ]:
        info = tarfile.TarInfo(name)
        info.size = len(content)
        archive.addfile(info, io.BytesIO(content))


def run(mode, *members, status=0):
    result = subprocess.run(
        [sys.argv[1], "tar", mode, "-", *members],
        input=data.getvalue(), capture_output=True, timeout=10,
    )
    assert result.returncode == status, (members, result)
    return result


assert run("-tf", "docs").stdout == b"docs/\ndocs/intro\ndocs/sub/page\n"
assert run("-tf", "docs/sub").stdout == b"docs/sub/page\n"
assert run("-xOf", "docs/", "docs/intro").stdout == b"a\0b"
missing = run("-tf", "docs/sub", "doc", status=1)
assert missing.stdout == b"docs/sub/page\n"
assert b"doc: not in archive" in missing.stderr
