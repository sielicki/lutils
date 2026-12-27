# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("getopt", "traditional", ("ab:", "-abvalue", "rest")),
    busybox("getopt", "quoted", ("-o", "ab:", "--", "x y", "-ab", "don't", "", "--", "-a")),
    busybox("getopt", "optional", ("-o", "c::", "--", "-c", "operand", "-ctwo")),
    busybox("getopt", "quiet-error", ("-q", "-o", "ab:", "--", "-xa", "-b")),
    busybox("getopt", "quiet-output", ("-Q", "-o", "a", "--", "-a", "rest")),
    busybox("getopt", "version-probe", ("-T",)),
    busybox("getopt", "long-flag", ("-o", "a", "-l", "all", "--", "--all")),
    busybox("getopt", "long-values", ("-o", "a", "-l", "file:,color::", "--", "first",
            "--color", "loose", "-a", "--file=don't=x", "--file", "--", "--color=red", "--", "--file")),
    busybox("getopt", "long-lists", ("-l", "dry-run, file:", "-lcolor::", "--", "",
            "--dry-run", "--file", "two words", "--color=", "--file=")),
    busybox("getopt", "long-prefix", ("-o", "", "-l", "verbose,ver:,version,all,always", "--",
            "--verb", "--ver=value", "--vers", "--al")),
    busybox("getopt", "long-empty", ("-o", "", "-l", "all,::", "--", "--all")),
    busybox("getopt", "long-errors", ("-n", "tool", "-o", "a", "-l", "all,file:", "--",
            "--all=x", "--unknown", "-a", "--file")),
    busybox("getopt", "long-ambiguous", ("-n", "tool", "-o", "", "-l", "color::,count:", "--",
            "--co", "--count=4")),
    busybox("getopt", "long-quiet", ("-q", "-u", "-o", "", "-l", "item:", "--",
            "--missing", "--item=two words", "--item")),
]
