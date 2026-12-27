"""Compare resulting paths and bytes. Clock timestamps are excluded from snapshots."""

from command_cases import coreutils

CASES = [
    *coreutils("touch", "multiple", ("a", "b", "a")),
    *coreutils("touch", "preserve-data", ("-am", "a", "b"), files=(("a", b"old\0"),)),
    *coreutils("touch", "no-create", ("-c", "absent", "existing"),
               files=(("existing", b"keep"),)),
    *coreutils("touch", "no-parent", ("--no-create", "absent/child")),
    *coreutils("touch", "dash-path", ("--", "-c", "-a")),
    *coreutils("touch", "follow-dangling", ("alias",), links=(("alias", "target"),)),
    *coreutils("touch", "skip-dangling", ("-c", "alias"), links=(("alias", "target"),)),
]
