# SPDX-License-Identifier: Apache-2.0
"""Mode bits, symlink policy and deterministic long listings."""

from command_cases import coreutils
from corpus import Case


FILES = (("bin/tool", b"run"), ("bin/data", b""), ("bin/sub/x", b"file"))
LINKS = (("bin/alias", "tool"), ("bin/dirlink", "sub"))
EXEC = (("bin/tool", 0o751),)
STAMP = 1600000000000000000
NAMES = (("tree/a2", b""), ("tree/a10", b""), ("tree/sub/f", b""),
         ("tree/b~", b""), ("tree/.hidden", b""), ("tree/a b", b""),
         ("tree/b.py", b""), ("tree/c.log", b""))


CASES = [
    *coreutils("ls", "classify-files", ("-1F", "bin"), files=FILES, modes=EXEC, links=LINKS),
    *coreutils("ls", "classify-operand", ("-1F", "bin/tool"), files=FILES, modes=EXEC),
    Case("gnu", "ls", "classify-bit-masks", ("-1", "--indicator-style=classify", "."),
         files=(("user", b""), ("group", b""), ("other", b""), ("plain", b"")),
         modes=(("user", 0o500), ("group", 0o410), ("other", 0o401), ("plain", 0o600))),
    Case("gnu", "ls", "file-type", ("-1", "--file-type", "bin"),
         files=FILES, modes=EXEC, links=LINKS),
    Case("gnu", "ls", "classify-link-operands", ("-1F", "bin/alias", "bin/dirlink", "broken"),
         files=FILES, modes=EXEC, links=LINKS + (("broken", "missing"),)),
    Case("gnu", "ls", "dereference-entries", ("-1LF", "bin"), files=FILES, modes=EXEC, links=LINKS),
    Case("gnu", "ls", "dereference-operand", ("-1HF", "bin/dirlink"),
         files=FILES, modes=EXEC, links=LINKS),
    Case("gnu", "ls", "dereference-dot", ("-1aHF", "bin/dirlink"),
         files=FILES, modes=EXEC, links=LINKS),
    Case("gnu", "ls", "long-operand", ("-l", "bin/tool"), files=FILES, modes=EXEC,
         mtimes_ns=(("bin/tool", STAMP),)),
    Case("gnu", "ls", "long-links", ("-lF", "bin"), files=FILES, modes=EXEC, links=LINKS,
         mtimes_ns=tuple((path, STAMP) for path in ("bin/tool", "bin/data", "bin/sub",
                                                   "bin/alias", "bin/dirlink"))),
    Case("gnu", "ls", "long-follow", ("-lL", "bin/alias"), files=FILES, modes=EXEC,
         links=LINKS, mtimes_ns=(("bin/tool", STAMP),)),
    Case("gnu", "ls", "no-color", ("-1", "--color=never", "bin"), files=FILES),
    Case("gnu", "ls", "no-backups", ("-1B", "tree"), files=NAMES),
    Case("gnu", "ls", "hide-pattern", ("-1", "--hide=a*", "tree"), files=NAMES),
    Case("gnu", "ls", "ignore-hidden", ("-1A", "--ignore=a*", "tree"), files=NAMES),
    Case("gnu", "ls", "directory-grouping", ("-1r", "--group-directories-first", "tree"), files=NAMES),
    Case("gnu", "ls", "extension-order", ("-1X", "tree"), files=NAMES),
    Case("gnu", "ls", "version-order", ("-1v", "tree"), files=NAMES),
    Case("gnu", "ls", "version-stems", ("-1a", "--sort=version", "."),
         files=tuple((name, b"") for name in (
             ".pkg10", ".pkg2", "pkg2.1", "pkg2.tar.gz", "pkg2~rc11", "pkg2~rc2",
             "pkg2", "pkg200000000000000000000", "pkg1000000000000000000000"))),
    Case("gnu", "ls", "version-ties", ("-1v", "v2", "v02", "v2", "v002"),
         files=(("v2", b""), ("v02", b""), ("v002", b""))),
    Case("gnu", "ls", "version-grouping", ("-1vrF", "--group-directories-first", "."),
         files=(("v2", b""), ("v10", b"")), dirs=("d2", "d10"), modes=(("v2", 0o755),)),
    Case("gnu", "ls", "shell-always", ("-1", "--quoting-style=shell-always", "tree"), files=NAMES),
    Case("gnu", "ls", "quoted-headers", ("-1R", "--quoting-style=shell-always", "a b"),
         files=(("a b/sub dir/file", b""),)),
    Case("gnu", "ls", "zero-terminated", ("--zero", "tree"),
         files=NAMES + (("tree/two\nlines", b""),)),
    Case("gnu", "ls", "zero-headers", ("--zero", "-R", "tree", "other"),
         files=NAMES + (("other/file", b""),)),
]
