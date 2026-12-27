# SPDX-License-Identifier: Apache-2.0
"""Exercise blockdev sector counts without access to real disks."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


blockdev = [sys.argv[1], "blockdev", "--getsz"]
failure = subprocess.run([*blockdev, "/dev/null"], capture_output=True, timeout=5)
reference = subprocess.run(["blockdev", "--getsz", "/dev/null"], capture_output=True, timeout=5)
assert failure.returncode == reference.returncode == 1, (failure, reference)
assert failure.stdout == reference.stdout == b"", (failure, reference)
assert failure.stderr == reference.stderr and failure.stderr, (failure, reference)

# Simulate a BLKGETSIZE64 response large enough to exceed 32 bits even in sectors.
stub = """
#include <errno.h>
#include <stddef.h>
#include <linux/fs.h>
#include <stdarg.h>
#include <sys/ioctl.h>

extern "C" int ioctl(int fd, unsigned long request, ...) noexcept {
    if (request != BLKGETSIZE64) {
        errno = ENOTTY;
        return -1;
    }
    va_list args;
    va_start(args, request);
    *va_arg(args, unsigned long long *) = 512ULL * 4294967299ULL;
    va_end(args);
    return 0;
}
"""
with tempfile.TemporaryDirectory() as tmp:
    library = Path(tmp, "device.so")
    subprocess.run(["c++", "-std=c++23", "-shared", "-fPIC", "-x", "c++", "-", "-o", library],
                   input=stub, text=True, check=True, timeout=15)
    result = subprocess.run([*blockdev, "/dev/null", "/dev/null"],
                            env={**os.environ, "LD_PRELOAD": str(library)},
                            capture_output=True, timeout=5)
    assert result.returncode == 0 and not result.stderr, result
    assert result.stdout == b"4294967299\n4294967299\n", result
