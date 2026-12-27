# SPDX-License-Identifier: Apache-2.0
"""Exercise shell patterns on paths, link targets and byte-exact archive names."""

from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    (root / "dir").mkdir()
    for name in (".A9.TXT", "abc", "abbc", "a*b?", "[abc", "]1", "azbxcbd"):
        (root / "dir" / name).touch()
    (root / "link").symlink_to("dir/.A9.TXT")

    for flag, pattern in (
        ("-iname", ".[a-z][[:digit:]].txt"),
        ("-name", "ab*bc"),
        ("-name", r"a\*b\?"),
        ("-name", "[abc"),
        ("-name", "[]-][!a-z]"),
        ("-name", "a*b*c*bd"),
        ("-path", "./*.TXT"),
        ("-ilname", "d*/.a?.txt"),
    ):
        args = [".", flag, pattern, "-print0"]
        expected = subprocess.run(["find", *args], cwd=work, capture_output=True, timeout=5)
        actual = subprocess.run([sys.argv[1], "find", *args], cwd=work,
                                capture_output=True, timeout=5)
        assert expected.returncode == actual.returncode == 0, (args, expected, actual)
        assert expected.stdout and expected.stdout == actual.stdout, (args, expected, actual)
        assert expected.stderr == actual.stderr == b"", (args, expected, actual)


def member(name, data):
    fields = (1, 0o100644, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(name) + 1, 0)
    record = b"070701" + b"".join(f"{n:08x}".encode() for n in fields) + name + b"\0"
    return record + bytes(-len(record) % 4) + data + bytes(-len(data) % 4)


archive = (member(b"raw/\xff", b"raw") + member(b"raw/?", b"literal") +
           member(b"raw/xy", b"pair") + member(b"TRAILER!!!", b""))
for patterns, output in (
    (["raw/?"], b"rawliteral"),
    (["raw/[?]"], b"literal"),
    (["raw/[![:print:]]", "raw/??"], b"rawpair"),
    (["r*y"], b"pair"),
):
    result = subprocess.run([sys.argv[1], "cpio", "-i", "--to-stdout", "--quiet", *patterns],
                            input=archive, capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (0, output, b""), (patterns, result)
