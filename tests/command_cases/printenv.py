# SPDX-License-Identifier: Apache-2.0
"""The reference runner sets LC_ALL, LANGUAGE and TZ for every process."""

from command_cases import coreutils

ABSENT = "LUTILS_TEST_ABSENT_F319E5"

CASES = [
    case
    for name, args in (
        ("empty-value", ("LANGUAGE",)),
        ("unset", (ABSENT,)),
        ("ordered-duplicates", ("TZ", "LC_ALL", "TZ")),
        ("missing-between-values", ("TZ", ABSENT, "LANG")),
        ("null-and-empty", ("-0", "LC_ALL", "LANGUAGE", "TZ")),
        ("long-null", ("--null", "LANG", "LANG")),
        ("literal-option", ("--", "--null", "LC_ALL")),
    )
    for case in coreutils("printenv", name, args)
]
