# SPDX-License-Identifier: Apache-2.0
"""Positive smoke checks for the initial text applets, run after the CI build."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile

BINARY = Path(sys.argv[1]).resolve()


def check(*args, data=b"", out=b"", code=0, files=None):
    with tempfile.TemporaryDirectory() as work:
        for name, content in (files or {}).items():
            Path(work, name).write_bytes(content)
            if args[0] == "diff":
                os.utime(Path(work, name), ns=(0, 0))
        proc = subprocess.run([BINARY, *args], input=data, capture_output=True,
                              cwd=work, timeout=10)
        if (proc.returncode, proc.stdout, proc.stderr) != (code, out, b""):
            raise AssertionError(f"{args}: {proc!r}")

check("test", "3", "-gt", "2")
check("test", "3", "-lt", "2", code=1)
check("[", "!", "-z", "abc", "]")
check("[", "4", "-eq", "4", "]")

check("expr", "13", "+", "4", out=b"17\n")
check("expr", "3", "=", "4", out=b"0\n", code=1)

check("factor", "12", "17", out=b"12: 2 2 3\n17: 17\n")
check("numfmt", "--to=iec", "1024", "1536", out=b"1.0K\n1.5K\n")

check("fmt", "-w", "7", data=b"one\ntwo three\n", out=b"one two\nthree\n")
check("fold", "-w3", data=b"abcd\n", out=b"abc\nd\n")
check("fold", "-b", "-w", "2", data=b"\xffabc", out=b"\xffa\nbc")

check("nl", "-ba", "-w2", data=b"a\n\nb\n", out=b" 1\ta\n 2\t\n 3\tb\n")
check("pr", "-t", "-d", data=b"one\ntwo\n", out=b"one\n\ntwo\n\n")
check("more", data=b"a\x00b\n", out=b"a\x00b\n")

check("od", "-An", "-tx1", data=b"A\xff", out=b" 41 ff\n")
check("hexdump", "-C", data=b"ABC\x00",
      out=b"00000000  41 42 43 00" + b" " * 39 + b"|ABC.|\n00000004\n")

check("printf", r"%s:%d%%\n", "a", "10", "b", "20", out=b"a:10%\nb:20%\n")
check("ptx", "-w", "17", data=b"one two\n", out=b"           one/\n     one   two\n")

check("shuf", "-n", "1", "-e", "single", out=b"single\n")
check("tsort", data=b"b c\na b\n", out=b"a\nb\nc\n")
check("join", "a", "b", files={"a": b"k 1\nv 2\n", "b": b"k A\nk B\n"},
      out=b"k 1 A\nk 1 B\n")

check("date", "-u", "-d", "@0", "+%Y-%m-%d %T", out=b"1970-01-01 00:00:00\n")
check("date", "-d", "@-1", "+%a %F %T", out=b"Wed 1969-12-31 23:59:59\n")
check("cal", "2", "2000", out=(
    b"    February 2000   \nSu Mo Tu We Th Fr Sa\n"
    b"       1  2  3  4  5\n 6  7  8  9 10 11 12\n"
    b"13 14 15 16 17 18 19\n20 21 22 23 24 25 26\n27 28 29            \n"
    b"                    \n"))

check("pathchk", "-p", "bin/ok-name")
check("dircolors", "-b", "-", data=b"DIR 01;34\n.txt 31\n",
      out=b"LS_COLORS='di=01;34:*.txt=31:';\nexport LS_COLORS\n")

check("sed", "-n", "2,3p", data=b"a\nb\nc\nd\n", out=b"b\nc\n")
check("sed", "-e", "1d", "-e", "s/a/A/g", data=b"a\naba\na", out=b"AbA\nA")

files = {"a": b"same\none\n", "b": b"same\ntwo\n"}
check("diff", "a", "b", files=files, code=1, out=b"2c2\n< one\n---\n> two\n")
check("diff", "-u", "a", "b", files=files, code=1,
      out=b"--- a\t1970-01-01 00:00:00.000000000 +0000\n"
          b"+++ b\t1970-01-01 00:00:00.000000000 +0000\n"
          b"@@ -1,2 +1,2 @@\n same\n-one\n+two\n")
check("sdiff", "-s", "-w", "15", "a", "b", files=files, code=1, out=b"one    | two\n")
