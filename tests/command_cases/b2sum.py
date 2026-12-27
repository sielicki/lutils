# SPDX-License-Identifier: Apache-2.0
"""Check a final partial block after a four MiB read."""

from command_cases import coreutils


SIZE = 4 * 1024 * 1024 + 1
CASES = coreutils("b2sum", f"boundary-{SIZE}", stdin=b"a" * SIZE)
