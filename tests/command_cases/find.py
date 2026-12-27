# SPDX-License-Identifier: Apache-2.0
"""GNU find expressions, ordered starting points and file output."""

from corpus import Case


TREE = (("tree/a2", b"alpha"), ("tree/a10", b"b"))
ROOTS = ("tree/a2", "tree/a10")
STAMP = 1_730_000_000_123_456_789

CASES = [
    Case("gnu", "find", "quit-no-implicit-print", ("tree", "-name", "a2", "-quit"), files=TREE),
    Case("gnu", "find", "print-quit", ("tree", "-name", "a2", "-print", "-quit"), files=TREE),
    Case("gnu", "find", "quit-skipped", (*ROOTS, "-name", "a2", "-o", "-quit"), files=TREE),
    Case("gnu", "find", "quit-stops-negation", (*ROOTS, "!", "-quit", "-o", "-delete"), files=TREE),
    Case("gnu", "find", "quit-postorder", ("dir", "other", "-depth", "-print", "-quit"),
         files=(("dir/sub/first", b""), ("other", b""))),
    Case("gnu", "find", "quit-flushes-batch",
         (*ROOTS, "-exec", "printf", "[%s]", "{}", "+", "-quit", "-print"), files=TREE),
    Case("gnu", "find", "quit-failed-batch",
         (*ROOTS, "-exec", "false", "{}", "+", "-quit"), files=TREE),
    Case("gnu", "find", "samefile-hardlink", (*ROOTS, "other", "-samefile", "tree/a2"),
         files=TREE, hardlinks=(("other", "tree/a2"),)),
    Case("gnu", "find", "samefile-symlink", (*ROOTS, "link", "-samefile", "link"),
         files=TREE, links=(("link", "tree/a2"),)),
    Case("gnu", "find", "samefile-logical", ("-L", *ROOTS, "link", "-samefile", "link"),
         files=TREE, links=(("link", "tree/a2"),)),
    Case("gnu", "find", "samefile-dangling", ("-L", "link", "other", "-samefile", "link"),
         links=(("link", "missing"), ("other", "missing"))),
    Case("gnu", "find", "newermt-date", ("tree", "-name", "a2", "-newermt", "2000-01-01"),
         files=TREE, mtimes_ns=(("tree/a2", STAMP),)),
    Case("gnu", "find", "newermt-strict", (*ROOTS, "-newermt", "@1730000000.123456789"),
         files=TREE, mtimes_ns=(("tree/a2", STAMP), ("tree/a10", STAMP + 1))),
    Case("gnu", "find", "fprint", ("tree", "-name", "a2", "-fprint", "list"), files=TREE),
    Case("gnu", "find", "fprint0", ("tree", "-name", "a2", "-fprint0", "list"), files=TREE),
    Case("gnu", "find", "fprintf", ("tree", "-name", "a2", "-fprintf", "list", r"%P\n"), files=TREE),
    Case("gnu", "find", "fprintf-binary", (*ROOTS, "-fprintf", "list", r"%p\0%s\n", "-print"),
         files=TREE),
    Case("gnu", "find", "unused-output", (*ROOTS, "-false", "-fprint", "list", "-fprint0", "new"),
         files=(*TREE, ("list", b"stale"))),
    Case("gnu", "find", "optimize-name", ("-O2", "tree", "-name", "a2"), files=TREE),
    Case("gnu", "find", "optimize-actions",
         ("-L", "-O2", "link", *ROOTS, "-size", "+0c", "-a", "-type", "f", "-name", "link",
          "-print", "-name", "a2", "-o", "!", "-name", "a2", "-type", "f", "-print0"),
         files=TREE, links=(("link", "tree/a2"),)),
    Case("gnu", "find", "roots-from-file", ("-files0-from", "roots", "-name", "a2"),
         files=(*TREE, ("roots", b"tree\0"))),
    Case("gnu", "find", "roots-from-stdin", ("-files0-from", "-", "-print0"),
         files=(("-print", b""), ("two\nlines", b"")), stdin=b"-print\0two\nlines\0"),
    Case("gnu", "find", "roots-quit", ("-files0-from", "-", "-print", "-quit"),
         files=TREE, stdin=b"tree/a2\0missing\0"),
    Case("gnu", "find", "roots-empty", ("-files0-from", "-"), files=TREE),
]
