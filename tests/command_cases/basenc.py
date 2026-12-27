"""Exercise the two digits that distinguish Base64 from Base64URL."""

from command_cases import coreutils


CASES = [
    *coreutils("basenc", "standard-digits", ["--base64"], stdin=b"\xfb\xff\xff"),
    *coreutils("basenc", "url-digits", ["--base64url"], stdin=b"\xfb\xff\xff"),
    *coreutils("basenc", "standard-decode", ["--base64", "-d"], stdin=b"+///\n"),
    *coreutils("basenc", "url-decode", ["--base64url", "-d"], stdin=b"-___\n"),
]
