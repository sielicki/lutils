# SPDX-License-Identifier: Apache-2.0
"""Check pidwait's explicit exact-name selectors against a private child."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

binary = sys.argv[1]

with tempfile.TemporaryDirectory() as directory:
    # Linux uses the symlink's basename as comm. Keep it under 16 bytes.
    target = Path(directory) / f"pw{os.getpid()}cat"
    target.symlink_to("/bin/cat")
    for option in ("-x", "--exact"):
        with subprocess.Popen([target], stdin=subprocess.PIPE) as child:
            cmd = [binary, "pidwait", option]
            miss = subprocess.run([*cmd, target.name[:-1]], capture_output=True, timeout=5)
            assert (miss.returncode, miss.stdout, miss.stderr) == (1, b"", b""), miss

            waiter = subprocess.Popen([*cmd, target.name], stdout=subprocess.PIPE,
                                      stderr=subprocess.PIPE)
            try:
                time.sleep(0.5)
                assert waiter.poll() is None, f"{option} returned while the child was alive"
                child.stdin.close()
                output = waiter.communicate(timeout=5)
                assert (waiter.returncode, output) == (0, (b"", b"")), (option, output)
            finally:
                if waiter.poll() is None:
                    waiter.kill()
                waiter.wait()
