# SPDX-License-Identifier: Apache-2.0
from command_cases import coreutils

CASES = [
    case
    for name, args in (
        ("group", ("-g",)),
        ("user-name", ("-un",)),
        ("group-name", ("-gn",)),
        ("separate-name-first", ("-n", "-u")),
        ("separate-group-first", ("-g", "-n")),
    )
    for case in coreutils("id", name, args)
]
