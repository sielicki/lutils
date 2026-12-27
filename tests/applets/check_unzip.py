# SPDX-License-Identifier: Apache-2.0
from io import BytesIO
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile


stream = BytesIO()
with zipfile.ZipFile(stream, "w") as archive:
    archive.writestr("newdir/member", b"payload")
with tempfile.TemporaryDirectory() as directory:
    runner = [str(Path(sys.argv[1]).resolve()), "unzip"]
    for options, data, code in ((["-p", "-"], stream.getvalue(), 0),
                                (["-t", "-"], stream.getvalue().replace(b"payload", b"changed"), 1),
                                (["-p", "-"], b"bad archive", 1),
                                (["-"], stream.getvalue(), 1)):
        result = subprocess.run([*runner, *options], input=data, cwd=directory,
                                capture_output=True, timeout=10)
        assert result.returncode == code and bool(result.stderr) == bool(code), result
        assert result.stdout == (b"" if code else b"payload"), result
        assert not list(Path(directory).iterdir())
