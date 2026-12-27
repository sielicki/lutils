# SPDX-License-Identifier: Apache-2.0
"""Query existing mounts and private paths without modifying mount state."""

from corpus import Case

CASES = [
    Case("behavior", "mountpoint", name, args, reference="util-linux",
         dirs=("ordinary",), links=(("alias", "ordinary"),))
    for name, args in (
        ("root", ("/",)),
        ("proc", ("-q", "/proc")),
        ("root-device", ("-d", "/")),
        ("proc-device", ("--fs-devno", "/proc/.")),
        ("quiet-device", ("-qd", "/")),
        ("ordinary-device", ("-d", "ordinary")),
        ("ordinary-alias", ("--quiet", "alias")),
        ("quiet-missing", ("-q", "absent")),
    )
]
