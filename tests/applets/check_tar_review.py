# SPDX-License-Identifier: Apache-2.0
"""Compare escaped member listings and raw stdout extraction with GNU tar."""

import io
import subprocess
import sys
import tarfile


data = io.BytesIO()
with tarfile.open(fileobj=data, mode="w", format=tarfile.USTAR_FORMAT) as archive:
    for name, content in [
        ("docs/one\ntwo", b"a\n\0\x1b"),
        (r"docs/one\ntwo", b"literal"),
        ("tabs\tand\rreturns", b""),
        ("controls\x1b[31m\x01\x7f\u009b", b""),
    ]:
        member = tarfile.TarInfo(name)
        member.size = len(content)
        archive.addfile(member, io.BytesIO(content))


def compare(*args):
    def run(command):
        result = subprocess.run(
            [*command, *args], input=data.getvalue(), capture_output=True, timeout=10,
        )
        assert result.returncode == 0 and not result.stderr, result
        return result.stdout

    expected = run(["tar"])
    actual = run([sys.argv[1], "tar"])
    assert actual == expected, (args, actual, expected)
    return actual


listing = compare("-tf", "-")
assert listing.count(b"\n") == 4 and b"\x1b" not in listing
assert compare("-xOf", "-", "docs/one\ntwo") == b"a\n\0\x1b"
