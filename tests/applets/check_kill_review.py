# SPDX-License-Identifier: Apache-2.0
"""Check kill's signal validation and ensure bad operands cannot signal a child."""

import signal
import subprocess
import sys


def reject(args, message):
    result = subprocess.run(
        [sys.argv[1], "kill", *args], capture_output=True, text=True, timeout=5,
    )
    assert (result.returncode, result.stdout, result.stderr) == (
        1, "", f"kill: {message}\n",
    ), result


# util-linux prints the numbered table one entry per line when stdout is a pipe.
aliases = {6: ("ABRT", "IOT"), 17: ("CHLD", "CLD"), 29: ("IO", "POLL")}
rows = []
for number in range(1, 32):
    names = aliases.get(number, (signal.Signals(number).name[3:],))
    rows.extend((number, name) for name in names)
rows.extend([(signal.SIGRTMIN, "RTMIN"), (signal.SIGRTMAX, "RTMAX")])
table = "\n".join(f"{int(n):2} {name:<8}" for n, name in rows)

for args in ([], ["-s"], ["--signal"], ["-s", "sigterm"], ["-USR1"], ["-0"]):
    reject(args, "not enough arguments")
for raw in ("NO_SUCH_SIGNAL", "65", "9xyz"):
    reject(["-s", raw], f"unknown signal {raw}; valid signals:\n{table}")
    reject(["-" + raw], f"invalid signal name or number: {raw}")

with subprocess.Popen(["cat"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
    pid = str(child.pid)
    reject(["-s", "SIG9", pid], f"unknown signal SIG9; valid signals:\n{table}")
    reject(["--signal", "SIG9", pid], f"unknown signal SIG9; valid signals:\n{table}")
    reject(["-SIG9", pid], "invalid signal name or number: SIG9")
    reject(["-TERM", pid, "bad-pid"], "expected a positive PID")
    assert child.communicate(b"alive", timeout=5)[0] == b"alive"
    assert child.returncode == 0
