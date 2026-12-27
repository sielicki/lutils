# SPDX-License-Identifier: Apache-2.0
from command_cases import coreutils

CASES = [
    case
    for name, args in (
        ("all", ("--all",)),
        ("ignore-one", ("--ignore=1",)),
        ("all-less-one", ("--all", "--ignore=1")),
        ("ignore-zero", ("--ignore=0",)),
        ("minimum", ("--ignore=1000000",)),
        ("minimum-all", ("--ignore=1000000", "--all")),
    )
    for case in coreutils("nproc", name, args)
]
