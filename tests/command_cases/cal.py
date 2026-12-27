# SPDX-License-Identifier: Apache-2.0
"""Compare fixed Gregorian months with util-linux's calendar grids."""

from corpus import Case


CASES = [
    Case("behavior", "cal", "first-full-gregorian-month",
         args=("10", "1752"), reference="util-linux"),
    Case("behavior", "cal", "common-century-february",
         args=("2", "1900"), reference="util-linux"),
    Case("behavior", "cal", "common-century-march",
         args=("3", "1900"), reference="util-linux"),
    Case("behavior", "cal", "leap-century-march",
         args=("3", "2000"), reference="util-linux"),
    Case("behavior", "cal", "monday-four-weeks",
         args=("-m", "2", "2021"), reference="util-linux"),
    Case("behavior", "cal", "monday-leap-day-alone",
         args=("--monday", "2", "2016"), reference="util-linux"),
    Case("behavior", "cal", "sunday-six-weeks",
         args=("5", "2021"), reference="util-linux"),
    Case("behavior", "cal", "monday-six-weeks",
         args=("-m", "5", "2021"), reference="util-linux"),
    Case("behavior", "cal", "last-supported-month",
         args=("12", "9999"), reference="util-linux"),
]
