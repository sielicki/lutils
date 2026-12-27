# SPDX-License-Identifier: Apache-2.0
"""Check live C stream buffering and the helper installed beside stdbuf."""

import os
from pathlib import Path
import select
import shutil
import subprocess
import sys
import tempfile


stdbuf = [sys.argv[1], "stdbuf"]
# Use C stdio to write, then block on a raw read so no implicit flush occurs.
child = """
import ctypes, os, sys
assert os.environ['_STDBUF_I'] == '1024'
assert os.environ['_STDBUF_E'] == '0'
assert sys.argv[2:] == ['--help', 'two words']
ctypes.CDLL(None).printf(sys.argv[1].encode())
assert os.read(0, 1) == b'x'
raise SystemExit(23)
"""

for option, message in [("-o0", "ready"), ("--output=L", "ready\n")]:
    command = [*stdbuf, "-i", "1K", "--error=0", option, "--",
               sys.executable, "-E", "-c", child, message, "--help", "two words"]
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        try:
            readable, _, _ = select.select([proc.stdout], [], [], 5)
            assert readable, f"{option} failed to flush stdout before exit"
            assert os.read(proc.stdout.fileno(), 32) == message.encode()
            proc.stdin.write(b"x")
            proc.stdin.flush()
            assert proc.wait(timeout=5) == 23
        finally:
            if proc.poll() is None:
                proc.kill()

for args in [["-iL", "true"], ["-ofoo", "true"], ["-o0"], ["true"]]:
    result = subprocess.run([*stdbuf, *args], capture_output=True, timeout=5)
    assert result.returncode == 125 and result.stderr, result

result = subprocess.run([*stdbuf, "-o0", "/nonexistent/lutils-absent"],
                        capture_output=True, timeout=5)
assert result.returncode == 127 and result.stderr, result

binary = (Path(sys.argv[1]).parent / "bin" / "stdbuf").resolve(strict=True)
helper = binary.parent / "lib" / "lutils-stdbuf.so"
env = os.environ.copy()
env.pop("LD_PRELOAD", None)

# A buffered fgetc can read ahead. Check the underlying file offset without
# assuming a particular buffer size, then bypass exit-time stdio flushing.
probe = r"""
import ctypes, os, sys
assert os.environ['LD_PRELOAD'] == sys.argv[1]
assert [os.environ['_STDBUF_' + s] for s in 'IOE'] == sys.argv[2:]
libc = ctypes.CDLL(None)
def stream(name):
    return ctypes.c_void_p.in_dll(libc, name)
assert libc.fgetc(stream('stdin')) == ord('a')
offset = os.lseek(0, 0, os.SEEK_CUR)
assert (offset == 1 if sys.argv[2] == '0' else offset > 1), offset
for name in ('stdout', 'stderr'):
    for byte in b'x\ny':
        assert libc.fputc(byte, stream(name)) == byte
os._exit(0)
"""

with tempfile.TemporaryFile(buffering=0) as source:
    source.write(b"abcdefgh")
    for options, modes, out, err in [
        (["-i0", "-oL", "-e1KiB"], ["0", "L", "1024"], b"x\n", b""),
        (["-i1K", "-o2kB", "-eL"], ["1024", "2000", "L"], b"", b"x\n"),
        (["-i0", "-o0", "-e0"], ["0", "0", "0"], b"x\ny", b"x\ny"),
    ]:
        source.seek(0)
        result = subprocess.run(
            [*stdbuf, *options, sys.executable, "-E", "-c", probe, helper, *modes],
            stdin=source, env=env, capture_output=True, timeout=5,
        )
        assert (result.returncode, result.stdout, result.stderr) == (0, out, err), result


# Make the original, working helper visible from both cwd and PATH. A copied
# binary must use its own installation or fail before starting the child.
def relocated(directory):
    return subprocess.run(
        [directory / "stdbuf", "-o0", sys.executable, "-E", "-c",
         "import os; print(os.environ['LD_PRELOAD'])"],
        cwd=binary.parent, env={**env, "PATH": str(binary.parent)},
        capture_output=True, timeout=5,
    )


with tempfile.TemporaryDirectory() as tmp:
    install = Path(tmp).resolve() / "bin"
    install.mkdir()
    shutil.copy2(binary, install / "stdbuf")
    result = relocated(install)
    assert result.returncode == 125 and not result.stdout and result.stderr, result

    (install / "lib").mkdir()
    local = install / "lib" / helper.name
    shutil.copy2(helper, local)
    result = relocated(install)
    expected = (0, os.fsencode(local) + b"\n", b"")
    assert (result.returncode, result.stdout, result.stderr) == expected, result

    # LD_PRELOAD treats spaces and colons as separators, even inside a path.
    for name in ("with space", "with:colon"):
        install = install.rename(install.with_name(name))
        result = relocated(install)
        assert result.returncode == 125 and not result.stdout and result.stderr, result
