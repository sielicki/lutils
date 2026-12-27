# SPDX-License-Identifier: Apache-2.0
"""Check fsfreeze parsing with only nonexistent targets in an empty directory."""
import subprocess
import sys
import tempfile


def check(*args, error):
    result = subprocess.run(
        [sys.argv[1], "fsfreeze", *args], cwd=tmp, capture_output=True, text=True, timeout=5
    )
    assert result.returncode == 1, (args, result)
    assert not result.stdout, (args, result)
    assert result.stderr == f"fsfreeze: {error}\n", (args, result)


with tempfile.TemporaryDirectory() as tmp:
    check("-f", "--", "--unfreeze", error="cannot open --unfreeze: No such file or directory")
    check("--unfreeze", "--", "-f", error="cannot open -f: No such file or directory")
    check("missing", "-u", error="cannot open missing: No such file or directory")
    conflict = "mutually exclusive arguments: --freeze --unfreeze"
    check("-f", "--unfreeze", error=conflict)
    check("-u", "--freeze", "missing", error=conflict)
    check("-f", "--", error="no filename specified")
    check("-u", "missing", "--", "another",
          error="unexpected number of arguments\nTry 'fsfreeze --help' for more information.")
    check("-f", "--unknown", error="unsupported option '--unknown'")
    check("--", "-u", error="neither --freeze or --unfreeze specified")
