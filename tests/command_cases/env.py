# SPDX-License-Identifier: Apache-2.0
"""Avoid printing the inherited runner environment."""

from command_cases import coreutils
from corpus import Case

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
    Case("gnu", "env", "null", ("-i", "-0", "A=a", "B=b")),
    Case("gnu", "env", "null-overwrite", ("--null", "-i", "A=old", "B=b\nc", "A=")),
    Case("gnu", "env", "null-with-command", ("-i0", "sh", "-c", "touch ran")),
    Case("gnu", "env", "split", ("-i", "-S", "/usr/bin/printf %s hello")),
    Case("gnu", "env", "split-options-and-tail",
         ("--split-string=-i /usr/bin/printf '<%s>' '' \"two words\" # stop", "--help", "A=b")),
    Case("gnu", "env", "split-escapes",
         ("-i", "-S", r"""/usr/bin/printf '%s|' a\_b "c\_d" \#x \t '\n' end\c ignored""")),
    Case("gnu", "env", "split-before-clear",
         ("-iS", "VALUE=${TZ} /bin/sh -c 'printf %s \"$VALUE\"; exit 17'")),
    Case("gnu", "env", "split-bad-quote", ("-S", "/bin/sh -c 'touch ran")),
    Case("gnu", "env", "split-bad-escape", ("-S", r"sh -c exit \x")),
    Case("gnu", "env", "chdir", ("-i", "--chdir=dir", "/bin/sh", "-c", "pwd"), dirs=("dir",)),
    Case("gnu", "env", "chdir-child", ("-iCdir", "X=ok", "/bin/sh", "-c",
                                        'printf %s "$X" > made; exit 23'), dirs=("dir",)),
    Case("gnu", "env", "chdir-no-command", ("-C", ".", "A=a")),
    Case("gnu", "env", "chdir-missing", ("-C", "no-dir", "/usr/bin/touch", "ran")),
    Case("gnu", "env", "debug", ("-i", "-v", "A=b")),
    Case("gnu", "env", "debug-split", ("--debug", "-S", "-i /usr/bin/printf %s ok")),
]
