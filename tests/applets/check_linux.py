# SPDX-License-Identifier: Apache-2.0
"""Smoke checks for Linux applets. Run on a Linux CI host."""
import fcntl
import os
from pathlib import Path
import subprocess
import sys
import tempfile

binary = sys.argv[1]


def run(*args, code=0):
    result = subprocess.run([binary, *args], capture_output=True, text=True, timeout=15)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout


host = os.uname()
assert run("arch").strip() == host.machine
assert run("uname", "-snrm").strip() == " ".join(
    [host.sysname, host.nodename, host.release, host.machine])
assert run("hostname", "-s").strip() == host.nodename.split(".")[0]
assert run("sysctl", "-n", "kernel.ostype").strip() == host.sysname
run("sysctl", "kernel.ostype=other", code=1)

for applet in (
    "arch chcpu dmesg fdisk free hostname hugetop lsblk lscpu lsipc lslocks "
    "lsmem lsns mount mountpoint nproc pgrep pidof pidwait pmap ps pwdx "
    "slabtop sysctl tload top uname uptime vmstat w watch"
).split():
    run(applet, "--unsupported-option", code=1)
run("chcpu", "--enable", "invalid-cpu", code=1)
run("mount", "missing-source", "missing-target", code=1)

assert int(run("nproc")) == len(os.sched_getaffinity(0))
assert run("nproc", "--ignore=999999").strip() == "1"
cpus = {int(line) for line in run("lscpu", "--parse=CPU").splitlines()
        if not line.startswith("#")}
assert os.sched_getaffinity(0) <= cpus
assert {int(line.split()[0]) for line in run("chcpu", "--list").splitlines()
        if line.endswith(" online")} == cpus

# Exercise hotplug only against a synthetic sysfs tree.
with tempfile.TemporaryDirectory() as directory:
    base = Path(directory) / "sys/devices/system/cpu"
    (base / "cpu1").mkdir(parents=True)
    (base / "online").write_text("0\n")
    (base / "present").write_text("0-2\n")
    control = base / "cpu1/online"
    control.write_text("0\n")
    run("chcpu", "--sysroot", directory, "-e", "0")
    for bad in ("1,2", "99", "../1", "2"):
        run("chcpu", "-s", directory, "--enable", bad, code=1)
    assert control.read_text() == "0\n"
    run("chcpu", "-s", directory, "--enable", "1")
    assert control.read_text() == "1\n"

mem = Path("/proc/meminfo").read_text().splitlines()
total_kib = int(next(line for line in mem if line.startswith("MemTotal:")).split()[1])
assert int(run("free", "-b").splitlines()[1].split()[1]) == total_kib * 1024
assert run("vmstat", "-s").splitlines()[0] == f"{total_kib:13d} K total memory"
assert "HugePages_Total:" in run("hugetop", "-o")
with tempfile.TemporaryDirectory() as directory:
    slab = Path(directory) / "slabinfo"
    slab.write_text("slabinfo - version: 2.1\nsmall 1 2 8 12 1\nlarge 3 4 128 10 1\n")
    assert run("slabtop", "--file", slab).splitlines()[1:] == [
        "large 3 4 128 512", "small 1 2 8 16"]

pid = str(os.getpid())
assert run("ps", "-p", pid, "-o", "pid=").strip() == pid
assert f"{pid}: {Path.cwd().resolve()}" in run("pwdx", pid)
assert "[stack]" in run("pmap", "self")
assert any(line.startswith(pid + " ") for line in run("top", "-b", "-n", "1").splitlines())
assert f"mnt {pid}" in run("lsns", "-p", pid)

name = Path("/proc/self/comm").read_text().strip()
assert pid in run("pidof", name).split()
assert pid in run("pgrep", "-x", name).split()
with tempfile.TemporaryDirectory() as directory:
    with subprocess.Popen([sys.executable, "-c", "import time; time.sleep(1)"]) as child:
        pidfile = Path(directory) / "pid"
        pidfile.write_text(str(child.pid) + "\n")
        run("pidwait", "-F", pidfile)
        assert child.wait(timeout=0.5) == 0

assert " on /proc type proc " in run("mount", "-t", "proc")
assert run("mountpoint", "-q", "/") == ""
with tempfile.TemporaryDirectory() as directory:
    run("mountpoint", "-q", directory, code=32)
assert "shmid" in run("lsipc", "-m")
with tempfile.TemporaryFile() as held:
    fcntl.flock(held, fcntl.LOCK_EX)
    assert f"{pid} FLOCK WRITE" in run("lslocks", "-p", pid)


def uptime_seconds():
    return int(float(Path("/proc/uptime").read_text().split()[0]))


assert uptime_seconds() <= int(run("uptime", "--raw")) <= uptime_seconds()
assert [line.split()[0] for line in run("tload").splitlines()] == ["1m", "5m", "15m"]
assert "load average:" in run("w")

assert run("watch", "-t", "-n", "0.1", "--count", "2",
           sys.executable, "-c", "print('sample')") == "sample\nsample\n"
assert run("watch", "-t", "--count", "1", sys.executable, "-c",
           "import sys; print(sys.argv[1])", "--help") == "--help\n"
with tempfile.TemporaryDirectory() as directory:
    log = Path(directory) / "messages"
    log.write_bytes(b"<6>[1] booted\n<3>failure > detail\n")
    assert run("dmesg", "--file", log) == "[1] booted\nfailure > detail\n"
    assert run("dmesg", "-r", "-F", log) == log.read_text()

partitions = Path("/proc/partitions").read_text().splitlines()
devices = {line.split()[-1] for line in partitions[1:] if line.strip()}
assert devices and {line.split()[0] for line in run("lsblk").splitlines()[1:]} == devices
with tempfile.TemporaryDirectory() as directory:
    image = Path(directory) / "disk.img"
    mbr = bytearray(512)
    mbr[510:] = b"\x55\xaa"
    mbr[450] = 0x83
    mbr[454:458] = (2048).to_bytes(4, "little")
    mbr[458:462] = (4096).to_bytes(4, "little")
    image.write_bytes(mbr)
    assert "1 2048 6143 4096 131" in run("fdisk", "-l", image)
    assert image.read_bytes() == mbr
ranges = run("lsmem", "-o", "RANGE").split("\n\n")[0].splitlines()
assert ranges[0] == "RANGE" and len(ranges) > 1
memory = Path("/sys/devices/system/memory")
size = int((memory / "block_size_bytes").read_text(), 16)
blocks = []
for span in ranges[1:]:
    first, last = (int(value, 16) for value in span.split("-"))
    assert first <= last and first % size == (last + 1) % size == 0
    blocks.extend(range(first // size, (last + 1) // size))
assert blocks == sorted(int(path.name[6:]) for path in memory.glob("memory[0-9]*"))
assert [line.split()[0] for line in run("lsmem", "-n").splitlines()] == [
    f"{block * size}-{(block + 1) * size - 1}" for block in blocks
]
