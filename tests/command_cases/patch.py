# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


DIFF = b"--- a/text\n+++ b/text\n@@ -1,3 +1,3 @@\n hi\n-old\n+new\n end\n"
TEXT = b"hi\nold\nend\n"
MULTI = (b"--- text\n+++ text\n@@ -1,2 +1,3 @@\n+start\n one\n two\n"
         b"@@ -4 +5 @@\n-last\n+done\n")

CASES = [
    busybox("patch", "strip", ("--dry-run", "-p1"), stdin=DIFF, files=(("text", TEXT),)),
    busybox("patch", "override", ("--dry-run", "other", "diff"),
            files=(("other", TEXT), ("diff", DIFF))),
    busybox("patch", "multiple", ("--dry-run", "-i", "diff"),
            files=(("text", b"one\ntwo\nthree\nlast\n"), ("diff", MULTI))),
    busybox("patch", "new-file", ("--dry-run",),
            stdin=b"--- /dev/null\n+++ file\n@@ -0,0 +1,2 @@\n+x\n+y\n"),
]
