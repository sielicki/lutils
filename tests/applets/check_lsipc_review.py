# SPDX-License-Identifier: Apache-2.0
"""Compare lsipc column validation and read-only projections with util-linux."""
import subprocess
import sys


def check(*args, code=0):
    def run(cmd):
        result = subprocess.run([*cmd, *args], capture_output=True, timeout=15)
        return result.returncode, result.stdout, result.stderr

    expected = run(["lsipc"])
    actual = run([sys.argv[1], "lsipc"])
    assert expected[0] == code, (args, expected)
    assert actual == expected, (args, actual, expected)


check("--output", "BAD", code=1)
check("-m", "--output=ID,NoSuchField,UID", code=1)
check("-o", "ID,NSEMS", "--queues", code=1)
check("--semaphores", "-oMSGS", code=1)
check("--output", "", code=1)
check("--output=id,uid,CPID,LPID,NATTCH", "-m")
check("--queues", "--noheadings", "-o", "MSGS,ID,LSPID,LRPID")
check("--semaphores", "-oID,NSEMS,CGID,CUID,GID,UID")
