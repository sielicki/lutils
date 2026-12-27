# SPDX-License-Identifier: Apache-2.0
"""Avoid printing the inherited runner environment."""

from command_cases import coreutils

CASES = [
    *coreutils("env", "empty", ("-i",)),
    *coreutils("env", "empty-value", ("--ignore-environment", "EMPTY=")),
    *coreutils("env", "embedded-equals", ("-i", "ARG=a=b c")),
    *coreutils("env", "overwritten", ("-i", "ARG=first", "ARG=last")),
    *coreutils("env", "unset-inherited", ("-u", "TZ", "sh", "-c",
                                          'printf "%s" "${TZ-absent}"')),
    *coreutils("env", "restore-after-unset", ("--unset=TZ", "TZ=UTC0", "sh", "-c",
                                             'printf "%s" "$TZ"')),
    *coreutils("env", "child-failure", ("sh", "-c", "exit 23")),
]
