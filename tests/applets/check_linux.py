"""Smoke checks for the read-only Linux applets. Run on a Linux CI host."""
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

assert int(run("nproc")) == len(os.sched_getaffinity(0))
assert run("nproc", "--ignore=999999").strip() == "1"
cpus = {int(line) for line in run("lscpu", "--parse=CPU").splitlines()
        if not line.startswith("#")}
assert os.sched_getaffinity(0) <= cpus
assert {int(line.split()[0]) for line in run("chcpu", "--list").splitlines()
        if line.endswith(" online")} == cpus
