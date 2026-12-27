# SPDX-License-Identifier: Apache-2.0
"""Online and present CPU tables."""

from corpus import Case

CASES = [
    Case("behavior", "lscpu", name, args, reference="util-linux")
    for name, args in (
        ("parse-short", ("-p=CPU",)),
        ("extended", ("--extended=CPU",)),
        ("extended-short", ("-e=CPU",)),
    )
]
