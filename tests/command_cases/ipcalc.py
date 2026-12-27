# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("ipcalc", "subnet", ("-mbnp", "192.0.2.41/27")),
    busybox("ipcalc", "default-route", ("-bnmp", "10.20.30.40/0")),
    busybox("ipcalc", "host", ("-bnp", "203.0.113.10/32")),
    busybox("ipcalc", "classful", ("-mn", "172.16.5.1")),
    busybox("ipcalc", "mask", ("-bnp", "10.20.30.40", "255.255.0.0")),
    busybox("ipcalc", "invalid-address", ("-sn", "300.20.30.40")),
]
