# SPDX-License-Identifier: Apache-2.0
"""Reject invalid WHOIS invocations before even the first connection."""

import socket
import subprocess
import sys


with socket.socket() as server:
    server.bind(("127.0.0.1", 0))
    server.listen()
    server.setblocking(False)
    command = [sys.argv[1], "whois", "-h127.0.0.1", f"-p{server.getsockname()[1]}"]
    for args in ([], ["-p0", "name"], ["-p65536", "name"], ["-pbad", "name"],
                 ["-h"], [""], ["first", "second\nextra"], ["name\rextra"]):
        result = subprocess.run([*command, *args], capture_output=True, timeout=5)
        assert result.returncode == 1 and not result.stdout and result.stderr, result
    try:
        server.accept()[0].close()
    except BlockingIOError:
        pass
    else:
        raise AssertionError("invalid arguments opened a connection")
