# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [busybox("adjtimex", "quiet-query", ("-q",))]
