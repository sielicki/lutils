"""Exercise the native interfaces as the unprivileged CI user."""
import os
import pwd
import re
import subprocess
import sys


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
