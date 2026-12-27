# SPDX-License-Identifier: Apache-2.0
from corpus import Case


def radio(i, name, kind, soft, hard):
    return tuple((f"root/sys/class/rfkill/rfkill{i}/{field}", f"{value}\n".encode())
                 for field, value in (("name", name), ("type", kind),
                                      ("soft", soft), ("hard", hard)))


FILES = radio(10, "hci0", "bluetooth", 1, 0) + radio(2, "phy0", "wlan", 0, 1)
WIFI = b"2: phy0: wlan\n\tSoft blocked: no\n\tHard blocked: yes\n"
BT = b"10: hci0: bluetooth\n\tSoft blocked: yes\n\tHard blocked: no\n"
CASES = [
    Case("behavior", "rfkill", "all", ("--sysroot", "root", "list"),
         files=FILES, expected=WIFI + BT),
    Case("behavior", "rfkill", "alias", ("--sysroot", "root", "list", "wifi"),
         files=FILES, expected=WIFI),
    Case("behavior", "rfkill", "index", ("--sysroot", "root", "list", "10"),
         files=FILES, expected=BT),
]
