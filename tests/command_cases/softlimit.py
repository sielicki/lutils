# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("softlimit", "open-files", ("-o", "64", "sh", "-c", "ulimit -n")),
    busybox("softlimit", "repeated-option", ("-o32", "-o", "64", "sh", "-c", "ulimit -n")),
    busybox("softlimit", "sizes", ("-f4096", "-c", "0", "python3", "-c",
            "import resource as r; print(r.getrlimit(r.RLIMIT_FSIZE)[0], r.getrlimit(r.RLIMIT_CORE)[0])")),
    busybox("softlimit", "cpu", ("-t", "30", "--", "sh", "-c", "ulimit -t")),
    busybox("softlimit", "exit-status", ("-o64", "sh", "-c", "exit 7")),
    busybox("softlimit", "child-flags", ("printf", "<%s>", "--help", "-o", "two words")),
]
