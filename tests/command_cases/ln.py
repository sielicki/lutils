# SPDX-License-Identifier: Apache-2.0
"""Link operations used in install and fixup phases."""

from command_cases import coreutils
from corpus import Case


CASES = [
    Case("gnu", "ln", "relative-fixup", ("-snrf", "out/share/data", "out/bin/tool"),
         files=(("out/share/data", b"payload"),), dirs=("out/bin", "out/other"),
         links=(("out/bin/tool", "../other"),)),
    Case("gnu", "ln", "relative-through-parent", ("-srf", "target/release", "alias"),
         dirs=("target/release", "stage/bin"), links=(("alias", "stage/bin"),)),
    Case("gnu", "ln", "relative-missing", ("--symbolic", "--relative", "missing/a", "out/x"),
         dirs=("out",)),
    Case("gnu", "ln", "terminfo", ("-sv", "db/tmux", "db/tmux-direct", "out/t"),
         files=(("db/tmux", b"one"), ("db/tmux-direct", b"two")), dirs=("out/t",)),
    *coreutils("ln", "replace-dangling", ("-sf", "../new", "out/link"),
               dirs=("out",), links=(("out/link", "missing"),)),
    *coreutils("ln", "target-directory", ("-t", "out", "a", "b"),
               dirs=("out",), files=(("a", b"one"), ("b", b"two"))),
    Case("gnu", "ln", "replace-hard-link", ("--force", "new", "old"),
         files=(("new", b"a"), ("old", b"b")), hardlinks=(("keep", "old"),)),
    Case("gnu", "ln", "verbose-quotes", ("-sv", "don't", "with\ttab")),
    Case("gnu", "ln", "backup-hard-link", ("-b", "src", "dst"),
         files=(("src", b"new"), ("dst", b"old"), ("dst~", b"older")),
         hardlinks=(("keep", "dst"),)),
    Case("gnu", "ln", "backup-numbered", ("-f", "--backup=numbered", "src", "dst"),
         files=(("src", b"new"), ("dst", b"old"))),
    Case("gnu", "ln", "backup-existing", ("--backup", "src", "dst"),
         files=(("src", b"new"), ("dst", b"old"), ("dst.~1~", b"one"),
                ("dst.~9~", b"nine"), ("dst.~011~", b"ignored"))),
    Case("gnu", "ln", "backup-symbolic", ("-sbvS.last", "-t", "out", "src"),
         dirs=("out",), links=(("out/src", "dangling"),)),
    Case("gnu", "ln", "backup-suffix", ("--suffix", ".bak", "src", "dst"),
         files=(("src", b"new"), ("dst", b"old"))),
    Case("gnu", "ln", "backup-simple", ("--backup=simple", "--suffix=.bak", "src", "dst"),
         files=(("src", b"new"), ("dst", b"old"), ("dst.~2~", b"two"))),
    Case("gnu", "ln", "backup-none", ("-bf", "--backup=none", "src", "dst"),
         files=(("src", b"new"), ("dst", b"old"))),
    Case("gnu", "ln", "backup-missing-source", ("-b", "missing", "dst"),
         files=(("dst", b"old"), ("dst~", b"older"))),
]
