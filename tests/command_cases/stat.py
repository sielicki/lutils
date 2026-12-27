# SPDX-License-Identifier: Apache-2.0
"""Compare stable stat fields across file types, paths and link policies."""

from command_cases import coreutils
from corpus import Case


CASES = [
    Case("gnu", "stat", "octal-size", ("--printf=%a %s\\n", "src"),
         files=(("src", b"new\n"),), modes=(("src", 0o751),)),
    Case("gnu", "stat", "quoted-link", ("-c", "%N", "symlink", "a link", "$HOME"),
         files=(("src", b"data"),),
         links=(("symlink", "src"), ("a link", "src"), ("$HOME", "src"))),
    Case("gnu", "stat", "quoted-paths", ("--printf", "%N|%%N|%n\\n", "a file", "d/link", "broken"),
         files=(("a file", b"x"),), links=(("d/link", "../a file"), ("broken", "missing\tleaf"))),
    Case("gnu", "stat", "quoted-dereference", ("-Lc", "%N %a %A %F", "link"),
         files=(("file", b"abc"),), links=(("link", "file"),), modes=(("file", 0o640),)),
    Case("gnu", "stat", "mode-flags", ("--format=%a %04a %#a %#03a %A %f", "file", "dir", "link"),
         files=(("file", b""),), dirs=("dir",), links=(("link", "dir"),),
         modes=(("file", 0o640), ("dir", 0o1755))),
    Case("gnu", "stat", "numeric-metadata", ("-c%u:%g:%h:%b:%B:%f", "empty"),
         files=(("empty", b""),), hardlinks=(("alias", "empty"),)),
    Case("gnu", "stat", "device-fields", ("-c", "%i %d %D %F %t:%T", "/dev/null")),
    Case("gnu", "stat", "shebang-time", ("--printf", "%y", "script"),
         files=(("script", b"#!/bin/sh\n"),), mtimes_ns=(("script", 946684800123456789),)),
    Case("gnu", "stat", "layer-size", ("--printf=%s", "layer.tar"),
         files=(("layer.tar", b"data"),)),
    Case("gnu", "stat", "printf-escapes", ("--printf=%n\\t%s\\n", "a", "b"),
         files=(("a", b"x"), ("b", b"xx"))),
    *coreutils("stat", "mixed-file-types", ("-c", "%n: %F", "empty", "data", "dir"),
               files=(("empty", b""), ("data", b"\x00")), dirs=("dir",)),
    *coreutils("stat", "binary-sizes", ("-c", "%n %s %h", "large", "small", "large"),
               files=(("small", b"\x00\xff"), ("large", b"x" * 4097))),
    *coreutils("stat", "escaped-percent", ("-c", "%%n=%%%n%% %s%%", "a %s file"),
               files=(("a %s file", b"abc"),)),
    *coreutils("stat", "multiline-format", ("-c", "%n\n\t%s bytes\n", "a", "b"),
               files=(("a", b""), ("b", b"ab\n"))),
    *coreutils("stat", "operand-spelling", ("-c", "%n %s", "./d//f", "d/../d/f"),
               files=(("d/f", b"data"),)),
    *coreutils("stat", "option-like-names", ("-c", "%n %s", "--", "-c", "-L", "--"),
               files=(("-c", b"one"), ("-L", b""), ("--", b"two\n"))),
    *coreutils("stat", "dangling-link-bytes", ("-c", "%n %F %s", "link"),
               links=(("link", "missing/café"),)),
    *coreutils("stat", "follow-relative-chain", ("-Lc", "%n %F %s", "first", "d/next"),
               files=(("target", b"xyz"),),
               links=(("first", "d/next"), ("d/next", "../target"))),
    *coreutils("stat", "intermediate-link", ("-c", "%n %F", "alias", "alias/file"),
               files=(("dir/file", b"data"),), links=(("alias", "dir"),)),
]
