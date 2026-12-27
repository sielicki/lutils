# SPDX-License-Identifier: Apache-2.0
"""Compare previews, modes and both ACL xattrs against the Linux acl package."""

from corpus import Case


def case(name, *args, directory=False):
    path = "sub" if directory else "src"
    return Case("behavior", "setfacl", name, (*args, path), reference="acl",
                files=() if directory else ((path, b"payload\n"),),
                dirs=(path,) if directory else (), modes=((path, 0o750 if directory else 0o640),))


CASES = [
    case("preview-access", "--test", "-m", "u:12345:r--"),
    case("remove-on-minimal", "-b"),
    case("explicit-mask", "-n", "-m", "u:12345:rw-,m::rw-"),
    case("new-mask-from-group", "--no-mask", "--modify=u:12345:rwx"),
    case("default-owner", "-m", "d:u::rwx", directory=True),
    case("remove-absent-default", "-k", directory=True),
    case("default-named", "-d", "-m", "u:12345:rw-", directory=True),
    case("mixed-preview", "--test", "-m", "g::r--,default:user:12345:rw-", directory=True),
    case("mixed-edit", "-m", "g::r--,default:user:12345:rw-", directory=True),
]
