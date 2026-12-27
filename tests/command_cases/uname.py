# SPDX-License-Identifier: Apache-2.0
from command_cases import coreutils

CASES = [
    case
    for name, args in (
        ("default", ()),
        ("machine", ("--machine",)),
        ("reverse-arguments", ("-m", "-r", "-s")),
        # GNU coalesces repeated fields. The pinned uutils rejects them.
        ("duplicate-fields", ("-nr", "-n", "--kernel-release")),
        ("kernel", ("--kernel-name", "--kernel-version")),
        ("all-explicit", ("-omvrns",)),
    )
    for case in coreutils("uname", name, args)
]
