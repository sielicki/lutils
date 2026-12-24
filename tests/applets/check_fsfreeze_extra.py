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
    check("-f", "--", "--unfreeze", error="--unfreeze: No such file or directory")
    check("--unfreeze", "--", "-f", error="-f: No such file or directory")
    check("missing", "-u", error="missing: No such file or directory")
    conflict = "--freeze and --unfreeze are mutually exclusive"
    check("-f", "--unfreeze", error=conflict)
    check("-u", "--freeze", "missing", error=conflict)
    check("-f", "--", error="expected one mountpoint")
    check("-u", "missing", "--", "another", error="expected one mountpoint")
    check("-f", "--unknown", error="unsupported option '--unknown'")
    check("--", "-u", error="expected --freeze or --unfreeze")
