# SPDX-License-Identifier: Apache-2.0
"""Check populated IPC tables without creating any host IPC objects."""
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as root:
    tables = Path(root, "proc/sysvipc")
    tables.mkdir(parents=True)
    (tables / "msg").write_text("key msqid perms cbytes qnum uid\n-1 1 640 256 7 100\n")
    (tables / "shm").write_text("key shmid perms size nattch uid\n0 2 3600 4096 1 200\n")
    (tables / "sem").write_text("key semid perms nsems uid\n10 3 666 50 100\n")
    Path(root, "etc").mkdir()
    Path(root, "etc/passwd").write_text("owner:x:100:100::/:/bin/sh\n")

    def objects(*flags):
        p = subprocess.run([sys.argv[1], "ipcs", "--sysroot", root, *flags],
                           capture_output=True, text=True, timeout=5, check=True)
        assert not p.stderr, p
        return [line.split() for line in p.stdout.splitlines() if line.startswith("0x")]

    msg = ["0xffffffff", "1", "owner", "640", "256", "7"]
    shm = ["0x00000000", "2", "200", "600", "4096", "1", "dest", "locked"]
    sem = ["0x0000000a", "3", "owner", "666", "50"]
    assert objects() == objects("-a") == [msg, shm, sem]
    assert objects("-qm") == [msg, shm]
    assert objects("-s") == [sem]
