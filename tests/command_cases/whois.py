# SPDX-License-Identifier: Apache-2.0
"""Compare the on-wire requests and terminal output with the pinned BusyBox."""

from command_cases import busybox

SERVER = ("-h", "127.0.0.1", "-p", "{port}")
CASES = [
    busybox("whois", "domain", (*SERVER, "example.test"), tcp=(
        (b"example.test\r\n", b"Domain Name: EXAMPLE.TEST\r\nStatus: active\r\n"),
    )),
    busybox("whois", "retry", (*SERVER, "missing.test"), tcp=(
        (b"missing.test\r\n", b"No exact match\r\n"),
        (b"domain missing.test\r\n", b"Still no match"),
    )),
    busybox("whois", "multiple", ("-i", *SERVER, "one.test", "two.test"), tcp=(
        (b"one.test\r\n", b"Domain: one.test\r\nwhois: 127.0.0.1\r\n"),
        (b"two.test\r\n", b"  Domain Name: two.test\nContact: J\xf6rg\n"),
    )),
    busybox("whois", "retry-success", (*SERVER, "--", "-query"), tcp=(
        (b"-query\r\n", b"whois: 127.0.0.1\r\n"),
        (b"domain -query\r\n", b"domain: example.test\n"),
    )),
]
