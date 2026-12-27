# SPDX-License-Identifier: Apache-2.0
"""Exercise the native interfaces as the unprivileged CI user."""
from pathlib import Path
import ctypes
import grp
import os
import pty
import pwd
import re
import stat
import struct
import subprocess
import sys
import tempfile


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

assert grp.getgrgid(os.getegid()).gr_name in run("groups").split()
assert int(run("df", ".").splitlines()[1].split()[0]) > 0
with tempfile.NamedTemporaryFile() as f:
    run("sync", f.name)
run("sync", "absent-file", status=1)

assert run("whoami") in run("pinky", "-l", run("whoami"))
# Linux x86-64 utmpx records. Keep the synthetic session database private.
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
with subprocess.Popen(["sleep", "15"]) as child:
    try:
        pid = str(child.pid)
        run("kill", "-0", pid)
        run("skill", "-0", "-p", pid)
        run("skill", pid, "-p", pid, status=1)
        assert child.poll() is None
        old = os.getpriority(os.PRIO_PROCESS, child.pid)
        run("renice", "19", pid, "invalid", status=1)
        assert os.getpriority(os.PRIO_PROCESS, child.pid) == old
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

assert run("nohup", "printf", "%s", "--help") == "--help"
assert run("nice") == str(os.getpriority(os.PRIO_PROCESS, 0))
assert run("nice", "-n", "0", "printf", "ok") == "ok"
assert run("nohup", "sh", "-c", "kill -HUP $$; printf alive") == "alive"
for tool, call in (("setpgid", "os.getpgrp()"), ("setsid", "os.getsid(0)")):
    assert run(tool, sys.executable, "-c", f"import os;print({call} == os.getpid())") == "True"
# No privilege required. A failed root change must not run the command.
with tempfile.TemporaryDirectory() as tmp:
    marker = Path(tmp, "forbidden")
    run("chroot", Path(tmp, "missing"), "touch", marker, status=125)
    assert not marker.exists()

# Never freeze a real filesystem, change reboot settings, or unmount a device.
with tempfile.TemporaryDirectory() as tmp:
    missing = Path(tmp, "absent")
    run("blockdev", "--getsize64", "/dev/null", status=1)
    run("fsfreeze", "--freeze", missing, status=1)
    run("umount", missing, status=1)
if Path("/proc/sys/kernel/ctrl-alt-del").exists():
    assert run("ctrlaltdel") in ("hard", "soft")

master, slave = pty.openpty()
try:
    run("stty", "-echo", stdin=slave)
    assert "-echo" in run("stty", "-a", stdin=slave).split()
    run("stty", "echo", stdin=slave)
    assert "echo" in run("stty", stdin=slave).split()
    p = subprocess.run([sys.argv[1], "mesg"], stderr=slave, stdout=subprocess.PIPE)
    assert (p.returncode, p.stdout.strip()) in ((0, b"is y"), (1, b"is n"))
finally:
    os.close(slave)
    os.close(master)

with tempfile.NamedTemporaryFile() as f:
    run("setfacl", "--set=u::rw-,g::r--,o::---", f.name)
    assert stat.S_IMODE(os.stat(f.name).st_mode) == 0o640
    assert run("getfacl", "-cp", f.name).splitlines() == ["user::rw-", "group::r--", "other::---"]
    assert run("chacl", "-l", f.name) == f"{f.name} [u::rw-,g::r--,o::---]"
    run("chacl", "u::rw-,g::---,o::---", f.name)
    assert stat.S_IMODE(os.stat(f.name).st_mode) == 0o600

user = pwd.getpwuid(os.getuid()).pw_name
assert run("su", user, "-c", "printf shell") == "shell"
run("su", "no-such-account-lutils", "-c", "exit 0", status=1)
run("login", "-f", "no-such-account-lutils", status=1)
assert run("newgrp", grp.getgrgid(os.getgid()).gr_name, input=b"printf grouped\n") == "grouped"
assert run("login", "-f", user, input=b'printf "%s" "$LOGNAME"\n').endswith(user)
