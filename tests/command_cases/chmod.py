# SPDX-License-Identifier: Apache-2.0
"""Compare octal chmod modes and path handling in private fixture trees."""

from command_cases import coreutils


CASES = [
    *coreutils("chmod", "enter-source-root", ("+x", "--", "root"), dirs=("root",)),
    *coreutils("chmod", "fixup", ("-R", "u+w,u-s,g-s", "root"),
               files=(("root/dir/file", b"data"), ("outside", b"safe")),
               links=(("root/alias", "../outside"),)),
    *coreutils("chmod", "conditional-exec", ("--recursive", "a+X,g=u,o-rwx", "root"),
               files=(("root/dir/file", b"data"),)),
    *coreutils("chmod", "literal-with-symbolic", ("--", "a+x", "input", "-R"),
               files=(("input", b""), ("-R", b""))),
    *coreutils("chmod", "trailing-recursion", ("640", "input", "-R"),
               files=(("input", b""), ("-R", b""))),
    *coreutils("chmod", "owner-read-only", ("400", "private"),
               files=(("private", b"\x00data\xff"),)),
    *coreutils("chmod", "extra-leading-zero", ("00751", "script"),
               files=(("script", b"payload\n"),)),
    *coreutils("chmod", "maximum-mode", ("7777", "empty"), dirs=("empty",)),
    *coreutils("chmod", "sticky-directory", ("1750", "shared/"),
               files=(("shared/untouched", b"data"),)),
    *coreutils("chmod", "mixed-operands", ("710", "one", "tree", "tree/two"),
               files=(("one", b"a"), ("tree/two", b"b"), ("tree/other", b"c"))),
    *coreutils("chmod", "relative-link-chain", ("0440", "alias"),
               links=(("alias", "links/next"), ("links/next", "../target")),
               files=(("target", b"linked\n"),)),
    *coreutils("chmod", "repeated-target", ("605", "dir/file", "dir/./file", "link"),
               files=(("dir/file", b"same"),), links=(("link", "dir/file"),)),
    *coreutils("chmod", "literal-names", ("660", "-", "two words", "line\nbreak"),
               files=(("-", b"dash"), ("two words", b"space"), ("line\nbreak", b"lf"))),
]
