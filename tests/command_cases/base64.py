# SPDX-License-Identifier: Apache-2.0
"""Cross a four MiB chunk during wrapping, decoding and newline handling."""

import base64

from command_cases import coreutils


CASES = [
    *coreutils("base64", "stream-chunk-boundary", ["-w", "5", "data"],
               files=(("data", b"abcde" * (4 * 1024 * 1024 // 5) + b"tail"),)),
    *coreutils("base64", "decode-stream-chunk-boundary", ["-d", "data"],
               files=(("data", base64.b64encode(b"abc") * 1_100_000),)),
    *coreutils("base64", "decode-newline-at-chunk-boundary", ["-d", "data"],
               files=(("data", b"A" * (4 * 1024 * 1024 - 1) + b"\n" + b"A" * 8),)),
]
