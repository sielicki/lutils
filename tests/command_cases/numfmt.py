# SPDX-License-Identifier: Apache-2.0
"""Reference comparisons for integer scaling, rounding, and suffixes."""

from command_cases import coreutils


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
]
