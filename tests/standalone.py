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
sizes = {}
for name in sorted(commands):
    path = directory / name
    info = path.lstat()
    assert stat.S_ISREG(info.st_mode) and os.access(path, os.X_OK), name
    assert not info.st_mode & (stat.S_ISUID | stat.S_ISGID), name
    assert (info.st_dev, info.st_ino) not in inodes, name
    inodes.add((info.st_dev, info.st_ino))
    sizes[name] = info.st_size

# Pulling in the Lean elaborator through an applet's imports can add 80 MB
# per executable even after stripping. Check both links on Linux, with room
# for toolchain changes and the static C runtime.
size_probes = ("true", "cat", "chmod", "wc", "mkdir", "base64", "setfacl", "diff3")
for name in size_probes:
    print(f"{name}: {sizes[name]:,} bytes")
print(f"Total executable bytes: {sum(sizes.values()):,}")
print("Largest executables:", sorted(sizes.items(), key=lambda item: -item[1])[:10])
if sys.platform == "linux":
    for name in sizes:
        assert sizes[name] < 24 * 1024 * 1024, f"Check Lean imports for {name} ({sizes[name]} bytes)"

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
if sys.argv[1:] == ["--static"]:
    assert not probe.stderr, "a static applet should have no loader trace"
else:
    assert (b"libSystem" if darwin else b"libc.so") in probe.stderr, "expected a loader trace"
assert b"libpcre" not in probe.stderr, probe.stderr
print("Verified grep -P byte offsets without loading libpcre")

print(f"Verified {len(commands)} independent executables")

subprocess.run([sys.executable, "tests/source_probe.py"], check=True)
