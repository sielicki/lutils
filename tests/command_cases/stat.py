"""Compare stable stat fields across file types, paths and link policies."""

from command_cases import coreutils


CASES = [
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
