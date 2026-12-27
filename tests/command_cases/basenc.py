# SPDX-License-Identifier: Apache-2.0
"""Exercise Base64 alphabet selection and streaming boundaries."""

from command_cases import coreutils


CASES = [
    *coreutils("basenc", "stream-chunk-boundary", ["--base64url", "-w", "5", "data"],
               files=(("data", b"abcde" * (4 * 1024 * 1024 // 5) + b"tail"),)),
    *coreutils("basenc", "z85-decode-stream-boundary", ["--z85", "-d", "data"],
               files=(("data", b"00000" * (4 * 1024 * 1024 // 5 + 1)),)),
    *coreutils("basenc", "standard-digits", ["--base64"], stdin=b"\xfb\xff\xff"),
    *coreutils("basenc", "url-digits", ["--base64url"], stdin=b"\xfb\xff\xff"),
    *coreutils("basenc", "standard-decode", ["--base64", "-d"], stdin=b"+///\n"),
    *coreutils("basenc", "url-decode", ["--base64url", "-d"], stdin=b"-___\n"),
]
