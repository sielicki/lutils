# SPDX-License-Identifier: Apache-2.0
from corpus import Case


CASES = [
    Case("behavior", "lsscsi", "inquiry", ("--sysroot", "root"),
         dirs=("root/sys/bus/scsi/devices/host2", "root/sys/bus/scsi/devices/target2:1:0"),
         files=(("root/sys/bus/scsi/devices/2:1:0:3/type", b"0\n"),
                ("root/sys/bus/scsi/devices/2:1:0:3/vendor", b"ATA     \n"),
                ("root/sys/bus/scsi/devices/2:1:0:3/model", b"  Test drive  \n"),
                ("root/sys/bus/scsi/devices/2:1:0:3/rev", b"1.0\n")),
         expected=b"[2:1:0:3]\tdisk\tATA\tTest drive\t1.0\n"),
    Case("behavior", "lsscsi", "unknown-type", ("--sysroot", "root"),
         files=(("root/sys/bus/scsi/devices/0:0:0:0/type", b"99"),),
         expected=b"[0:0:0:0]\t(99)\t\t\t\n"),
]
