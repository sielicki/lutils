# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("envdir", "first-line", ("env", "sh", "-c", 'printf "<%s> <%s>" "$KEY" "$1"', "sh", "a b"),
            files=(("env/KEY", b"  two words \t\nignored\n"), ("env/.hidden", b"ignored"))),
    busybox("envdir", "unset-vs-empty", ("env", "sh", "-c", 'printf "%s %s" "${LC_ALL-unset}" "${KEY-unset}"'),
            files=(("env/LC_ALL", b""), ("env/KEY", b"\n"))),
    busybox("envdir", "length-limit", ("env", "sh", "-c", 'printf "%s" "$LONG"'),
            files=(("env/LONG", b"x" * 300),)),
    busybox("envdir", "cwd-and-status", ("env", "sh", "-c", 'test -f existing && exit 7'),
            dirs=("env",), files=(("existing", b"file"),)),
]
