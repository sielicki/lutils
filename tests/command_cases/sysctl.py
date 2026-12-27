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
    )
]
