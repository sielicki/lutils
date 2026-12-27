# SPDX-License-Identifier: Apache-2.0
"""Check top's PID selection against live processes in Linux CI."""
import os
import subprocess
import sys

command = [sys.argv[1], "top"]
pid = str(os.getpid())


def snapshot(*args):
    with subprocess.Popen([*command, *args], stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True) as child:
        output, errors = child.communicate(timeout=15)
        assert child.returncode == 0, (args, errors)
        summary, header, *rows = output.splitlines()
        assert summary.split()[:2] == ["Tasks:", str(len(rows))], output
        assert header.startswith("PID "), output
        return str(child.pid), [row.split()[0] for row in rows]


assert snapshot("-b", "-n", "1", "-p", pid, "-o", "RES")[1] == [pid]
child_pid, selected = snapshot("-p", f"{pid},0", "--pid", pid, "-b")
assert sorted(selected) == sorted([pid, child_pid]), selected
assert snapshot("-p", "2147483647")[1] == []

for args in [("-p",), ("-p", "-1"), ("-p", f"{pid},bad"), ("-p", f"{pid},")]:
    result = subprocess.run([*command, *args], capture_output=True, timeout=15)
    assert result.returncode == 1 and result.stderr and not result.stdout, (args, result)
