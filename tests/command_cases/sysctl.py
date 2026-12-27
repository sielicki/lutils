# SPDX-License-Identifier: Apache-2.0
"""Read-only key selection and ordered output."""

from corpus import Case

CASES = [
    Case("behavior", "sysctl", name, args, reference="procps")
    for name, args in (
        ("pair", ("kernel.ostype",)),
        ("names", ("-N", "kernel.ostype", "kernel.osrelease")),
        ("slash-values", ("-n", "kernel/ostype", "kernel/osrelease")),
        ("repeat-values", ("--values", "kernel.ostype", "kernel.osrelease", "kernel.ostype")),
        ("long-names", ("--names", "kernel.osrelease")),
        ("pairs", ("kernel.osrelease", "kernel.ostype")),
        ("ignore-missing", ("-e", "missing.option")),
        ("ignore-pairs", ("--ignore", "kernel/ostype", "missing.option", "kernel.osrelease")),
        ("ignore-values", ("-en", "missing.option", "kernel.ostype", "kernel.lutils_missing_key")),
        ("ignore-names", ("-N", "--ignore", "kernel/lutils_missing_key", "kernel/ostype")),
        ("report-missing", ("missing.option", "kernel.ostype", "kernel.lutils_missing_key")),
    )
]
