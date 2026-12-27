# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


DIFF = b"--- a/text\n+++ b/text\n@@ -1,3 +1,3 @@\n hi\n-old\n+new\n end\n"
TEXT = b"hi\nold\nend\n"
MULTI = (b"--- text\n+++ text\n@@ -1,2 +1,3 @@\n+start\n one\n two\n"
         b"@@ -4 +5 @@\n-last\n+done\n")
REPLACE = b"--- a/src\n+++ b/src\n@@ -1 +1 @@\n-old\n+new\n"
INSERT = b"--- a/src\n+++ b/src\n@@ -1,2 +1,3 @@\n one\n+added\n two\n"
APPLIED = b"one\nadded\ntwo\n"

CASES = [
    busybox("patch", "strip", ("--dry-run", "-p1"), stdin=DIFF, files=(("text", TEXT),)),
    busybox("patch", "override", ("--dry-run", "other", "diff"),
            files=(("other", TEXT), ("diff", DIFF))),
    busybox("patch", "multiple", ("--dry-run", "-i", "diff"),
            files=(("text", b"one\ntwo\nthree\nlast\n"), ("diff", MULTI))),
    busybox("patch", "new-file", ("--dry-run",),
            stdin=b"--- /dev/null\n+++ file\n@@ -0,0 +1,2 @@\n+x\n+y\n"),
    busybox("patch", "apply-strip", ("-p1",), files=(("src", b"old\n"),), stdin=REPLACE),
    busybox("patch", "forward", ("-p1", "-N"), files=(("src", b"old\n"),), stdin=REPLACE),
    busybox("patch", "force", ("-p1", "-f"), files=(("src", b"old\n"),), stdin=REPLACE),
    busybox("patch", "forward-applied", ("-p1", "-N"), files=(("src", APPLIED),), stdin=INSERT),
    busybox("patch", "force-applied", ("-p1", "-f"), files=(("src", APPLIED),), stdin=INSERT),
    busybox("patch", "forward-replaced", ("-p1", "-N"), files=(("src", b"new\n"),), stdin=REPLACE),
    busybox("patch", "force-replaced", ("-p1", "-f"), files=(("src", b"new\n"),), stdin=REPLACE),
    busybox("patch", "forward-mixed", ("-p1", "-N"),
            files=(("src", APPLIED + b"middle\nlast\n"),),
            stdin=INSERT + b"@@ -4 +5 @@\n-last\n+done\n"),
    busybox("patch", "forward-shorter", ("-p1", "-N"),
            files=(("src", b"first\nadded\nbridge\ntail\n"),),
            stdin=(b"--- a/src\n+++ b/src\n@@ -1,4 +1,3 @@\n first\n+added\n-x\n-y\n bridge\n"
                   b"@@ -5 +4 @@\n-tail\n+end\n")),
    busybox("patch", "forward-dry-run", ("-p1", "--dry-run", "-f", "-N"),
            files=(("src", APPLIED),), stdin=INSERT),
    busybox("patch", "apply-nested", ("-p", "1"), files=(("dir/text", TEXT),),
            modes=(("dir/text", 0o751),), stdin=DIFF.replace(b"/text", b"/dir/text")),
    busybox("patch", "apply-override", ("other", "diff"),
            files=(("other", TEXT), ("diff", DIFF))),
    busybox("patch", "apply-multiple", ("-i", "diff"),
            files=(("text", b"one\ntwo\nthree\nlast\n"), ("diff", MULTI))),
    busybox("patch", "apply-new-file", ("-p1",),
            stdin=b"--- /dev/null\n+++ b/file\n@@ -0,0 +1,2 @@\n+x\n+y\n"),
]
