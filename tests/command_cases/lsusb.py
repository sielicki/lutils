# SPDX-License-Identifier: Apache-2.0
from corpus import Case


BASE = "root/sys/bus/usb/devices/"
IDS = (("busnum", b"2\n"), ("devnum", b"15\n"), ("idVendor", b"ABCD\n"), ("idProduct", b"9\n"))
CASES = [
    Case("behavior", "lsusb", "product", ("--sysroot", "root"),
         dirs=(BASE + "2-1:1.0",),
         files=tuple((BASE + "2-1/" + key, value) for key, value in IDS) +
               ((BASE + "2-1/manufacturer", b" Example \n"), (BASE + "2-1/product", b"USB Hub\n")),
         expected=b"Bus 002 Device 015: ID abcd:0009 Example USB Hub\n"),
    Case("behavior", "lsusb", "missing-labels", ("--sysroot", "root"),
         files=tuple((BASE + "2-1/" + key, value) for key, value in IDS),
         expected=b"Bus 002 Device 015: ID abcd:0009 \n"),
]
