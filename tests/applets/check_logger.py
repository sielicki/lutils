# SPDX-License-Identifier: Apache-2.0
"""Receive local syslog messages without sending anything to the system socket."""

from pathlib import Path
import re
import socket
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work, socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as server:
    server.bind(str(Path(work, "log")))
    server.settimeout(3)
    cmd = [sys.argv[1], "logger", "-u", "log", "-t", "example"]
    stamp = rb"[A-Z][a-z]{2} [ \d]\d \d\d:\d\d:\d\d "
    p = subprocess.run([*cmd, "-s", "-p", "user.info", "--", "100%", "--help"],
                       cwd=work, capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (0, b"", b"example: 100% --help\n"), p
    packet = server.recv(4096)
    assert re.fullmatch(b"<14>" + stamp + b"example: 100% --help", packet), packet
    p = subprocess.run(cmd, cwd=work, input=b"first\n\nlast", capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (0, b"", b""), p
    for line in (b"first", b"last"):
        packet = server.recv(4096)
        assert re.fullmatch(b"<13>" + stamp + b"example: " + line, packet), packet
    p = subprocess.run([*cmd, "-u", "absent", "message"], cwd=work, capture_output=True, timeout=5)
    assert p.returncode and not p.stdout and p.stderr, p
