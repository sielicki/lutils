# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("chpst", "new-session", ("-P", "python3", "-c", "import os; print(os.getsid(0) == os.getpid())")),
    busybox("chpst", "directory", ("-e", "env", "printenv", "LUTILS_TEST"),
            files=(("env/LUTILS_TEST", b"values here   \nignored"),)),
    busybox("chpst", "combined", ("-P", "-eenv", "--", "sh", "-c", 'printf "%s" "$LUTILS_TEST"; exit 23'),
            files=(("env/LUTILS_TEST", b"value\n"),)),
    busybox("chpst", "child-flags", ("printf", "<%s>", "--help", "-P", "two words")),
]
