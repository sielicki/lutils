# SPDX-License-Identifier: Apache-2.0
"""Cross a four MiB chunk during encoding and decoding."""

import base64

from command_cases import coreutils


CASES = [
    *coreutils("base32", "stream-chunk-boundary", ["-w", "5", "data"],
               files=(("data", b"abcde" * (4 * 1024 * 1024 // 5) + b"tail"),)),
    *coreutils("base32", "decode-stream-chunk-boundary", ["-d", "data"],
               files=(("data", base64.b32encode(b"abcde") * 550_000),)),
]
