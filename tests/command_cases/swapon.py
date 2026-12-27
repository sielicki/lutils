# SPDX-License-Identifier: Apache-2.0
from corpus import Case


SWAPS = (("root/proc/swaps", b"Filename Type Size Used Priority\n"
          b"/swapfile file 1536 0 -2\n/dev/zram0 partition 1024 512 50\n"),)
CASES = [
    Case("behavior", "swapon", "live-names", ("--show=NAME,TYPE,PRIO", "--raw"),
         reference="util-linux"),
    Case("behavior", "swapon", "raw", ("--sysroot", "root", "--show", "--raw"), files=SWAPS,
         expected=b"NAME TYPE SIZE USED PRIO\n/swapfile file 1.5M 0B -2\n/dev/zram0 partition 1M 512K 50\n"),
    Case("behavior", "swapon", "bytes",
         ("--sysroot", "root", "--show=SIZE,USED", "--bytes", "--raw", "--noheadings"),
         files=SWAPS, expected=b"1572864 0\n1048576 524288\n"),
]
