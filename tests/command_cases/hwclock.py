# SPDX-License-Identifier: Apache-2.0
from corpus import Case


CASES = [
    Case("behavior", "hwclock", "epoch", ("--sysroot", "root"),
         files=(("root/sys/class/rtc/rtc0/since_epoch", b"0\n"),),
         expected=b"Thu Jan  1 00:00:00 1970  0.000000 seconds\n"),
    Case("behavior", "hwclock", "second-rtc", ("--sysroot", "root", "-ru", "-f", "/dev/rtc1"),
         files=(("root/sys/class/rtc/rtc1/since_epoch", b"946684799\n"),),
         expected=b"Fri Dec 31 23:59:59 1999  0.000000 seconds\n"),
]
