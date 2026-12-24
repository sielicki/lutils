"""Exercise the native interfaces as the unprivileged CI user."""
import os
import pwd
import re
import subprocess
import sys


def run(*args, status=0, **kwargs):
    p = subprocess.run([sys.argv[1], *args], capture_output=True, timeout=5, **kwargs)
    assert p.returncode == status, (args, p.returncode, p.stderr)
    return p.stdout.decode().rstrip("\n")


assert run("id", "-u") == str(os.geteuid())
assert run("id", "-g") == str(os.getegid())
assert run("whoami") == run("id", "-un") == pwd.getpwuid(os.geteuid()).pw_name
assert re.fullmatch("[0-9a-f]{8}", run("hostid"))
try:
    login = os.getlogin()
except OSError:
    run("logname", status=1)
else:
    assert run("logname") == login

from pathlib import Path
import stat
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    f = Path(tmp, "input")
    f.touch()
    run("chmod", "640", f)
    assert stat.S_IMODE(f.stat().st_mode) == 0o640
    run("chmod", "888", f, status=1)
    run("chown", str(os.getuid()), f)
    run("chgrp", str(os.getgid()), f)
    run("mkfifo", Path(tmp, "fifo"))
    run("mknod", Path(tmp, "pipe"), "p")
    assert all(Path(tmp, n).is_fifo() for n in ("fifo", "pipe"))

import grp
assert grp.getgrgid(os.getegid()).gr_name in run("groups").split()
assert int(run("df", ".").splitlines()[1].split()[0]) > 0
with tempfile.NamedTemporaryFile() as f:
    run("sync", f.name)
run("sync", "absent-file", status=1)

assert run("whoami") in run("pinky", "-l", run("whoami"))
# Linux x86-64 utmpx records. Keep the synthetic session database private.
import struct
with tempfile.NamedTemporaryFile() as f:
    for user in (b"zed", b"alice"):
        record = bytearray(384)
        struct.pack_into("<h", record, 0, 7)  # USER_PROCESS
        record[8:12] = b"tty1"
        record[44:44+len(user)] = user
        f.write(record)
    f.flush()
    assert run("users", f.name) == "alice zed"
    assert run("who", f.name).startswith("zed\ttty1\t")
    assert run("last", "-f", f.name).startswith("alice\ttty1\t")

# Signal zero checks process existence without sending a signal.
import ctypes
with subprocess.Popen(["sleep", "15"]) as child:
    try:
        pid = str(child.pid)
        run("kill", "-0", pid)
        run("skill", "-0", "-p", pid)
        run("kill", "-0", "0", status=1)
        level = min(19, os.getpriority(os.PRIO_PROCESS, child.pid) + 1)
        run("renice", "-n", str(level), "-p", pid)
        assert os.getpriority(os.PRIO_PROCESS, child.pid) == level
        run("snice", "+" + str(level), "-p", pid)
    finally:
        child.terminate()
# Use a unique comm for the smoke process; select exactly that name.
libc = ctypes.CDLL(None)
name = f"lut{os.getpid()}"
assert libc.prctl(15, name.encode(), 0, 0, 0) == 0
run("pkill", "-0", "-x", name)
