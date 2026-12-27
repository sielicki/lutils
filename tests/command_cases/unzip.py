# SPDX-License-Identifier: Apache-2.0
from io import BytesIO
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo

from command_cases import busybox


def archive(method):
    data = BytesIO()
    with ZipFile(data, "w") as output:
        output.writestr(ZipInfo("first"), b"hello", compress_type=method)
        output.writestr(ZipInfo("sub/name"), bytes(range(256)) * 180, compress_type=method)
    return data.getvalue()


CASES = [
    busybox("unzip", "stored", ("-p", "a.zip"), files=(("a.zip", archive(ZIP_STORED)),)),
    busybox("unzip", "deflated", ("-p", "b.zip", "sub/name"),
            files=(("b.zip", archive(ZIP_DEFLATED)),)),
    busybox("unzip", "test", ("-tq", "c.zip"), files=(("c.zip", archive(ZIP_DEFLATED)),)),
    busybox("unzip", "list", ("-l", "z.zip"), files=(("z.zip", archive(ZIP_STORED)),)),
    busybox("unzip", "list-quiet", ("-ql", "z.zip"), files=(("z.zip", archive(ZIP_DEFLATED)),)),
    busybox("unzip", "extract-quiet", ("-q", "z.zip"), files=(("z.zip", archive(ZIP_STORED)),)),
    busybox("unzip", "extract-selected", ("z.zip", "sub/name"),
            files=(("z.zip", archive(ZIP_DEFLATED)),)),
]
