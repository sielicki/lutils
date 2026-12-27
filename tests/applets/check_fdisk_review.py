# SPDX-License-Identifier: Apache-2.0
"""Check fdisk list errors and recovery using only temporary image files."""

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def run(command, args, cwd):
    result = subprocess.run(
        [*command, *args], cwd=cwd, capture_output=True, text=True, timeout=10
    )
    return result.returncode, result.stdout, result.stderr


lutils = [sys.argv[1], "fdisk"]
reference = shutil.which("fdisk")
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    short = root / "-short.img"
    short.write_bytes(bytes(511))
    missing = "fdisk: cannot open missing-device: No such file or directory\n"
    for args, errors in [
        (["-l", "missing-device"], missing),
        (["--list", "--", "-short.img", ".", "-short.img/child", "missing-device"],
         "fdisk: cannot open -short.img: Invalid argument\n"
         "fdisk: cannot open .: Is a directory\n"
         "fdisk: cannot open -short.img/child: Not a directory\n" + missing),
    ]:
        result = run(lutils, args, root)
        assert result == (1, "", errors), (args, result)
        if reference:
            expected = run([reference], args, root)
            assert result == expected, (args, result, expected)

    image = root / "disk.img"
    mbr = bytearray(512)
    mbr[510:] = b"\x55\xaa"
    mbr[450] = 0x83
    mbr[454:458] = (1).to_bytes(4, "little")
    mbr[458:462] = (3).to_bytes(4, "little")
    contents = mbr + bytes(3 * 512)
    image.write_bytes(contents)
    image.chmod(0o444)
    status, output, errors = run(lutils, ["-l", "missing-device", image.name], root)
    assert (status, errors) == (1, missing), (status, output, errors)
    assert "1 1 3 3 131" in output.splitlines(), output
    assert image.read_bytes() == contents
    assert short.read_bytes() == bytes(511)
    assert not (root / "missing-device").exists()
