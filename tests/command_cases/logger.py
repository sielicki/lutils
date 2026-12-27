# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    # Do not submit test messages to the runner's system logger.
    busybox("logger", "empty-input", ("-s", "-p", "user.notice", "-t", "lutils-test")),
    busybox("logger", "blank-lines", ("-s", "-t", "lutils-test"), stdin=b"\n\n"),
    busybox("logger", "invalid-priority", ("-p", "unknown-level")),
    busybox("logger", "invalid-facility", ("-p", "unknown-facility.info")),
]
