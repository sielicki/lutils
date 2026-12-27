# SPDX-License-Identifier: Apache-2.0
"""Keep a word open across a four MiB read."""

from command_cases import coreutils


CASES = coreutils("wc", "word-across-read-boundary", ["-w", "input"],
                  files=(("input", b"a" * (4 * 1024 * 1024 + 3) + b" b\n"),))
