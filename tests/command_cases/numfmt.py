# SPDX-License-Identifier: Apache-2.0
"""Reference comparisons for numfmt input units, rounding, and formatting."""

from command_cases import coreutils
from corpus import Case


CASES = [
    *coreutils("numfmt", "unscaled-leading-zeros",
               ("--suffix", " bytes", "--", "000", "00042", "001024")),
    *coreutils("numfmt", "si-kilo-threshold",
               ("--to=si", "0", "999", "1000", "1001")),
    *coreutils("numfmt", "si-precision-change",
               ("--to=si", "9899", "9900", "9999", "10000", "10001")),
    *coreutils("numfmt", "si-large-powers",
               ("--to=si", "1000000", "1000000000", "1000000000000",
                "1000000000000000", "1000000000000000000")),
    *coreutils("numfmt", "iec-fractional-tenths",
               ("--to=iec", "1000", "1023", "1025", "1126", "1127")),
    *coreutils("numfmt", "iec-whole-rounding",
               ("--to=iec", "10240", "10241", "15360", "15361")),
    *coreutils("numfmt", "iec-i-byte-suffix",
               ("--to", "iec-i", "--suffix=B", "512", "2048", "1048576", "1610612736")),
    *coreutils("numfmt", "stdin-rates",
               ("--to=si", "--suffix=B/s"), stdin=b"45\n1250\n2345678\n"),
    *coreutils("numfmt", "stdin-from-iec", ("--from=iec",), stdin=b"1K\n"),
    *coreutils("numfmt", "stdin-auto-to-si", ("--from=auto", "--to=si"), stdin=b"1K\n"),
    *coreutils("numfmt", "stdin-format-width", ("--format=%8f",), stdin=b"1500\n2048\n"),
    *coreutils("numfmt", "stdin-round-down", ("--to=si", "--round=down"), stdin=b"1500\n2048\n"),
    Case("gnu", "numfmt", "auto-mixed-units",
         ("--from=auto", "--suffix=B", "1kB", "1.5KB", "1.5KiB", "2MiB", "42")),
    Case("gnu", "numfmt", "format-fixed-width",
         ("--from=iec", "--to=si", "--format=[%-8.2f]", "1K", "1.5M")),
    Case("gnu", "numfmt", "format-zero-pad",
         ("--format=%08.2f", "--", "-12.25", "42", "10.50")),
    Case("gnu", "numfmt", "round-carry", ("--to=si", "999999", "999999999")),
    Case("gnu", "numfmt", "bad-suffix-after-value", ("--from=auto", "1Ki", "2x", "3Mi")),
    Case("gnu", "numfmt", "missing-i", ("--from=iec-i", "2Mi", "1K")),
    Case("gnu", "numfmt", "multiple-formats", ("--format=%f:%f", "12")),
    *(Case("gnu", "numfmt", f"signed-{method}",
           ("--to=iec", f"--round={method}", "--", "1280", "-1280", "10241", "-10241"))
      for method in ("up", "down", "from-zero", "towards-zero", "nearest")),
]
