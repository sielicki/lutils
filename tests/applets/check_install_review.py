# SPDX-License-Identifier: Apache-2.0
"""Check private creation and final permissions for install in a scratch directory."""

from pathlib import Path
import resource
import signal
import stat
import subprocess
import sys
import tempfile


def limit_copy():
    # Force the child to get a short write followed by EFBIG.
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (4096, 4096))


def install(command, dest, **kwargs):
    return subprocess.run([*command, "source", dest], cwd=root, capture_output=True,
                          timeout=10, **kwargs)


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    data = bytes(range(256)) * 513
    (root / "source").write_bytes(data)
    applet = [sys.argv[1], "install"]

    for command, name in [(["install"], "reference"), (applet, "installed")]:
        result = install(command, name, umask=0o077)
        assert result.returncode == 0 and not result.stdout and not result.stderr, result
        target = root / name
        assert target.read_bytes() == data
        assert stat.S_IMODE(target.stat().st_mode) == 0o755

    # A failed copy must never expose partial data, even with a permissive umask.
    result = install(applet, "partial", umask=0, preexec_fn=limit_copy)
    assert result.returncode == 1 and not result.stdout and result.stderr, result
    partial = root / "partial"
    assert partial.read_bytes() == data[:4096]
    assert stat.S_IMODE(partial.stat().st_mode) == 0o600

    (root / "alias").symlink_to("partial")
    result = install(applet, "alias")
    assert result.returncode == 1 and not result.stdout and result.stderr, result
    assert (root / "alias").is_symlink()
    result = subprocess.run([*applet, "-s", "--strip-program=false", "source", "failed"],
                            cwd=root, capture_output=True, timeout=10)
    assert result.returncode == 1 and not (root / "failed").exists(), result
    assert partial.read_bytes() == data[:4096]
    assert stat.S_IMODE(partial.stat().st_mode) == 0o600
