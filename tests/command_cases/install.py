"""Reference checks for installing new files and creating directory trees."""

from command_cases import coreutils


CASES = [
    *coreutils("install", "empty-renamed", ("src/empty", "bin/tool"),
               files=(("src/empty", b""),), dirs=("bin",)),
    *coreutils("install", "copy-buffer-tail", ("payload", "copy"),
               files=(("payload", bytes(range(256)) * 256 + b"\xff"),)),
    *coreutils("install", "hidden-basename", ("src/.café data", "share/"),
               files=(("src/.café data", b"contents\n"), ("share/keep", b"unchanged"))),
    *coreutils("install", "dash-basename", ("./src/-d", "."),
               files=(("src/-d", b"file\n"),)),
    *coreutils("install", "source-symlink", ("alias", "bin"),
               files=(("src/tool", b"target\n"),), links=(("alias", "src/tool"),),
               dirs=("bin",)),
    *coreutils("install", "directory-symlink", ("src/tool", "bin"),
               files=(("src/tool", b"data"),), dirs=("stage/bin",),
               links=(("bin", "stage/bin"),)),
    *coreutils("install", "shared-parents", ("-d", "tree/lib/pkg", "tree/lib/doc", "tree/bin")),
    *coreutils("install", "repeat-directories", ("-d", "stage", "stage/bin", "stage/bin"),
               files=(("stage/keep", b"unchanged"),)),
    *coreutils("install", "directory-components", ("-d", "./-stage//./data files/")),
]
