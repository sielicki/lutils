# SPDX-License-Identifier: Apache-2.0
"""Check that each registered command has its own unprivileged entry point."""

import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile

from corpus import implemented_utilities


# Generated C belongs to the Lean build. Only OS bindings live in native/.
# Check their source too, since a loader call can hide behind a platform guard
# or an error path which no single run will execute.
native = Path(__file__).resolve().parents[1] / "native"
loader = re.compile(r"\b(?:dlopen|dlmopen|dlsym|LoadLibrary(?:Ex)?[AW]?|GetProcAddress)\s*\(")
backends = re.compile(
    r'^\s*#\s*include\s*[<"](?:dlfcn|regex|fnmatch|pcre2?|archive(?:_entry)?|'
    r'zlib|bzlib|lzma|zstd|sys/acl|acl/libacl)\.h[>"]', re.MULTILINE,
)
for path in native.rglob("*"):
    if not path.is_file():
        continue
    assert path.suffix in {".cpp", ".hpp"}, path
    source = path.read_text(encoding="utf-8")
    assert not loader.search(source), f"dynamic loader in {path}"
    assert not backends.search(source), f"native backend in {path}"

directory = Path("bazel-bin/bin").resolve()
commands = implemented_utilities()
inodes = set()
for name in sorted(commands):
    path = directory / name
    info = path.lstat()
    assert stat.S_ISREG(info.st_mode) and os.access(path, os.X_OK), name
    assert not info.st_mode & (stat.S_ISUID | stat.S_ISGID), name
    assert (info.st_dev, info.st_ino) not in inodes, name
    inodes.add((info.st_dev, info.st_ino))

# Track the cost of importing proof elaborators through common modules.
for name in ("true", "cat", "chmod", "wc", "mkdir"):
    print(f"{name}: {(directory / name).stat().st_size:,} bytes")
print(f"Total executable bytes: {sum((directory / name).stat().st_size for name in commands):,}")

# Neither argv[0] nor an applet name in argv[1] may redirect the entry point.
with tempfile.TemporaryDirectory() as tmp:
    alias = Path(tmp) / "true"
    alias.symlink_to(directory / "false")
    assert subprocess.run([alias, "true"], timeout=10).returncode == 1
    assert subprocess.run([directory / "true", "false"], timeout=10).returncode == 0
    assert subprocess.run([directory / "[", "foo", "]"], timeout=10).returncode == 0

# Check the loader trace for grep -P. In the C locale a
# non-UTF-8 prefix must still count towards the byte offset.
darwin = sys.platform == "darwin"
trace = {"DYLD_PRINT_LIBRARIES": "1"} if darwin else {"LD_DEBUG": "libs"}
probe = subprocess.run(
    [directory / "grep", "-Pbo", r"(?<=id=)([a-z]+):\1\b"],
    input=b"\xffid=abc:abc\nid=abc:xyz\n", capture_output=True, timeout=10,
    env={**os.environ, "LC_ALL": "C", **trace},
)
assert (probe.returncode, probe.stdout) == (0, b"4:abc:abc\n"), probe
assert (b"libSystem" if darwin else b"libc.so") in probe.stderr, "expected a loader trace"
assert b"libpcre" not in probe.stderr, probe.stderr
print("Verified grep -P byte offsets without loading libpcre")

print(f"Verified {len(commands)} independent executables")
