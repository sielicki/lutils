# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("getopt", "traditional", ("ab:", "-abvalue", "rest")),
    busybox("getopt", "quoted", ("-o", "ab:", "--", "x y", "-ab", "don't", "", "--", "-a")),
    busybox("getopt", "optional", ("-o", "c::", "--", "-c", "operand", "-ctwo")),
    busybox("getopt", "quiet-error", ("-q", "-o", "ab:", "--", "-xa", "-b")),
    busybox("getopt", "quiet-output", ("-Q", "-o", "a", "--", "-a", "rest")),
    busybox("getopt", "version-probe", ("-T",)),
]
