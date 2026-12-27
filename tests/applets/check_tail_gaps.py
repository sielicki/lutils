# SPDX-License-Identifier: Apache-2.0
"""Compare tail +N with GNU tail and require output before EOF."""

from pathlib import Path
import select
import subprocess
import sys
import tempfile

TAIL = [sys.argv[1], "tail"]
CHUNK = 8 * 1024


def compare(args, data):
    expected = subprocess.run(["tail", *args], input=data, capture_output=True, timeout=5)
    actual = subprocess.run([*TAIL, *args], input=data, capture_output=True, timeout=5)
    assert expected.returncode == 0 and not expected.stderr, expected
    assert (actual.returncode, actual.stdout, actual.stderr) == (0, expected.stdout, b""), args


binary = bytes(range(256)) * 65
for start in (0, 1, CHUNK, CHUNK + 1, CHUNK + 2, len(binary) + 2):
    compare(["-c", f"+{start}"], binary)

for flags, sep in [([], b"\n"), (["-z"], b"\0")]:
    for size in (CHUNK - 1, CHUNK, CHUNK + 1):
        data = b"x" * size + sep + b"y" * CHUNK + sep + b"\xfflast"
        for start in (2, 3, 4):
            compare([*flags, "-n", f"+{start}"], data)

with tempfile.TemporaryDirectory() as tmp:
    empty, full = Path(tmp, "empty"), Path(tmp, "full")
    empty.touch()
    full.write_bytes(b"skip\nkeep")
    compare(["-n", "+2", full, empty, full], b"")

# Older host versions omit the quotes. The corpus checks this against pinned GNU tail.
p = subprocess.run([*TAIL, "-v", "-c", "+1"], input=b"", capture_output=True, timeout=5)
assert (p.returncode, p.stdout, p.stderr) == (0, b"==> 'standard input' <==\n", b""), p

# Give tail a complete chunk but keep the writer open until stdout is ready.
data = b"skip\n" + b"x" * (CHUNK - 5)
for args in (["-n", "+2"], ["-c", "+6"]):
    with subprocess.Popen([*TAIL, *args], bufsize=0, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        try:
            for i in range(0, CHUNK, select.PIPE_BUF):
                block = data[i:i + select.PIPE_BUF]
                assert select.select([], [proc.stdin], [], 5)[1], args
                written = proc.stdin.write(block)
                assert written == len(block), args
            assert select.select([proc.stdout], [], [], 5)[0], args
            output, errors = proc.communicate(timeout=5)
            assert (proc.returncode, output, errors) == (0, data[5:], b""), args
        finally:
            if proc.poll() is None:
                proc.kill()
