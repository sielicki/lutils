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
]
