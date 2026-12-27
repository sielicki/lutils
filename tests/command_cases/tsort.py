# SPDX-License-Identifier: Apache-2.0
"""Use graphs with a unique ordering so both providers can check exact output."""

from command_cases import coreutils


_PREFIX = b"x" * 8192

CASES = [
    *coreutils("tsort", "blank-input", stdin=b" \t\n\n  \t"),
    *coreutils("tsort", "repeated-singleton", stdin=b"only only\nonly only\n"),
    *coreutils("tsort", "split-pairs", ("-",),
               stdin=b"\n  link\n\tinstall  compile\tlink\n\nscan\ncompile"),
    *coreutils("tsort", "late-prerequisites",
               stdin=b"a d\na c\na b\nb d\nc d\nb c\n"),
    *coreutils("tsort", "parallel-edges",
               stdin=b"mid end\nstart mid\nstart end\nmid end\nstart mid\n"),
    *coreutils("tsort", "dash-prefixed-file", ("--", "-edges"),
               stdin=b"ignore stdin\n",
               files=(("-edges", b"-- -\n- -v\n# --\n"),)),
    *coreutils("tsort", "distinct-utf8-labels",
               stdin="café 中\ncafe\u0301 café\n中 Ω\n".encode()),
    *coreutils("tsort", "long-common-prefix",
               stdin=_PREFIX + b"b sink\n" + _PREFIX + b"a " + _PREFIX + b"b\n"),
    *coreutils("tsort", "reverse-chain",
               stdin=b"".join(f"{i} {i + 1}\n".encode() for i in reversed(range(512)))),
]
