# SPDX-License-Identifier: Apache-2.0
"""Directory merges, update choices and destination backups."""

from command_cases import coreutils
from corpus import Case

PAIR = (("src", b"new\n"), ("dst", b"old\n"))
TIMES = (("src", 1600000000000000000), ("dst", 1700000000000000000))

CASES = [
    *coreutils("mv", "merge-outputs", ("-t", "dst", "src/doc", "src/man"),
               files=(("src/doc", b"d"), ("src/man/page", b"m"), ("dst/keep", b"k"))),
    *coreutils("mv", "target-long", ("--target-directory", "dst", "--", "-tool"),
               files=(("-tool", b"abc"),), dirs=("dst",)),
    *coreutils("mv", "replace-dir", ("-T", "new", "old"),
               files=(("new/file", b"payload"),), dirs=("old",)),
    Case("gnu", "mv", "font-targets", ("-vt", "fonts", "space name", "mono"),
         files=(("space name", b"a"), ("mono", b"b")), dirs=("fonts",)),
    Case("gnu", "mv", "verbose-escaping", ("--verbose", "don't", "tab\tname"),
         files=(("don't", b"x"),)),
    Case("gnu", "mv", "update-none", ("--update=none", "src", "dst"),
         files=PAIR, mtimes_ns=TIMES, check_mtimes=("src", "dst")),
    Case("gnu", "mv", "update-none-link", ("--update=none", "-f", "src", "dst"),
         files=(("src", b"keep"),), links=(("dst", "missing"),)),
    Case("gnu", "mv", "update-none-fail", ("--update=none-fail", "src", "dst"), files=PAIR),
    Case("gnu", "mv", "update-all", ("-u", "--update=all", "src", "dst"),
         files=PAIR, mtimes_ns=TIMES, check_mtimes=("dst",)),
    Case("gnu", "mv", "update-missing", ("--update=none", "-t", "out", "a", "b"),
         files=(("a", b"a"), ("b", b"b"), ("out/a", b"keep"))),
    Case("gnu", "mv", "no-copy", ("--no-copy", "src", "dst"), files=PAIR),
    Case("gnu", "mv", "no-copy-link", ("--no-copy", "src", "dst"),
         files=(("dst", b"old"),), links=(("src", "missing"),)),
    Case("gnu", "mv", "backup", ("-b", "src", "dst"), files=PAIR,
         mtimes_ns=TIMES, check_mtimes=("dst", "dst~")),
    Case("gnu", "mv", "backup-numbered", ("--backup=numbered", "src", "dst"), files=PAIR),
    Case("gnu", "mv", "backup-existing", ("-b", "src", "dst"),
         files=PAIR + (("dst.~2~", b"prior"),)),
    Case("gnu", "mv", "backup-suffix", ("-b", "-S", ".bak", "src", "dst"), files=PAIR),
    Case("gnu", "mv", "backup-link", ("-vbS.bak", "src", "dst"),
         files=(("src", b"new"), ("referent", b"keep")), links=(("dst", "referent"),)),
    Case("gnu", "mv", "backup-hardlinks", ("-b", "src", "dst"),
         files=(("src", b"keep"),), hardlinks=(("dst", "src"),)),
    Case("gnu", "mv", "backup-skip", ("--backup", "--update=older", "src", "dst"),
         files=PAIR, mtimes_ns=TIMES, check_mtimes=("src", "dst")),
    Case("gnu", "mv", "backup-directory", ("-bT", "src", "dst"),
         files=(("src/new", b"new"), ("dst/old", b"old"))),
]
