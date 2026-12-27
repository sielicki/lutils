# SPDX-License-Identifier: Apache-2.0
from corpus import Case


FILES = (("src", b"data"),)
MODES = (("src", 0o640),)
CASES = [
    Case("behavior", "getfacl", "numeric-compact", ("-cn", "src"),
         reference="acl", files=FILES, modes=MODES),
    Case("behavior", "getfacl", "numeric-header", ("--numeric", "src"),
         reference="acl", files=FILES, modes=MODES),
    Case("behavior", "getfacl", "default-file", ("-c", "-d", "src"),
         reference="acl", files=FILES, modes=MODES),
    Case("behavior", "getfacl", "default-header", ("--default", "src", "dir"),
         reference="acl", files=FILES, dirs=("dir",)),
    Case("behavior", "getfacl", "both", ("-adn", "--", "-file"),
         reference="acl", files=(("-file", b""),)),
]
