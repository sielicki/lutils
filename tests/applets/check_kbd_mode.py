# SPDX-License-Identifier: Apache-2.0
"""Emulate KDGKBMODE on an ordinary file. No real console is required."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


stub = """
#include <errno.h>
#include <fcntl.h>
#include <linux/kd.h>
#include <stdarg.h>
#include <stdlib.h>
#include <sys/ioctl.h>

extern "C" int ioctl(int fd, unsigned long request, ...) noexcept {
    if (request == KDSKBMODE) _Exit(90);
    if (request != KDGKBMODE) {
        errno = ENOTTY;
        return -1;
    }
    int flags = fcntl(fd, F_GETFL);
    if ((flags & O_ACCMODE) != O_RDONLY || !(flags & O_NONBLOCK)) _Exit(91);
    const char *mode = getenv("TEST_KEYBOARD_MODE");
    if (!mode) _Exit(92);
    va_list args;
    va_start(args, request);
    *va_arg(args, int *) = atoi(mode);
    va_end(args);
    return 0;
}
"""

with tempfile.TemporaryDirectory() as tmp:
    library = Path(tmp, "keyboard.so")
    subprocess.run(["c++", "-std=c++23", "-shared", "-fPIC", "-x", "c++", "-", "-o", library],
                   input=stub, text=True, check=True, timeout=15)
    tty = Path(tmp, "tty")
    tty.write_bytes(b"unchanged")
    cmd = [sys.argv[1], "kbd_mode", "-C", tty]
    env = {**os.environ, "LD_PRELOAD": str(library)}
    for i, mode in enumerate(["raw (scancode)", "default (ASCII)", "mediumraw (keycode)",
                              "Unicode (UTF-8)", "off", "unknown"]):
        env["TEST_KEYBOARD_MODE"] = str(i)
        p = subprocess.run(cmd, env=env, capture_output=True, timeout=5)
        expected = f"The keyboard is in {mode} mode\n".encode()
        assert (p.returncode, p.stdout, p.stderr) == (0, expected, b""), p
    # Invalid requests must fail before issuing even a read-only ioctl.
    del env["TEST_KEYBOARD_MODE"]
    for invalid in [["-a"], ["-k"], ["-s"], ["-u"], ["-C"], ["extra"], ["--", "-u"]]:
        p = subprocess.run([*cmd, *invalid], env=env, capture_output=True, timeout=5)
        assert p.returncode == 1 and not p.stdout and p.stderr, p
    assert tty.read_bytes() == b"unchanged"

# The diagnostic used to truncate the path and drop the OS error at PATH_MAX + 256.
long_path = "d" * 5000
p = subprocess.run([sys.argv[1], "kbd_mode", "-C", long_path], capture_output=True, timeout=5)
assert p.returncode == 1 and not p.stdout, p
assert p.stderr == f"kbd_mode: can't open '{long_path}': File name too long\n".encode(), p
