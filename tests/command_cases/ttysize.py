# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("ttysize", "default"),
    busybox("ttysize", "height", ("h",)),
    busybox("ttysize", "width", ("width",)),
    busybox("ttysize", "reordered", ("h", "w", "h")),
]
