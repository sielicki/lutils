# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


SPEC = (b"message='from setup'\n"
        b"first:\n\tprintf '%s %s\\n' \"$TARGET\" \"$message\"\n"
        b"other:\n\tprintf '%s\\n' \"$TARGET\" \"$@\" > result\n"
        b"bad:\n\texit 7\n"
        b"stop:\n\tfalse\n\tprintf 'continued\\n'\n")
DEFAULT = (("Mimfile", SPEC),)

CASES = [
    busybox("mim", "first", files=DEFAULT),
    busybox("mim", "explicit", ("-f", "tasks", "other", "one two", "three", "--help"),
            files=(("tasks", SPEC),)),
    busybox("mim", "unknown", ("missing",), files=DEFAULT),
    busybox("mim", "status", ("bad",), files=DEFAULT),
    busybox("mim", "stop-on-error", ("-e", "stop"), files=DEFAULT),
]
