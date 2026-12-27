# SPDX-License-Identifier: Apache-2.0
"""Compare resulting paths and bytes. Only compare fixed timestamps."""

from command_cases import coreutils
from corpus import Case

CASES = [
    *(Case("gnu", "touch", name, (*args, "dest"), check_mtimes=("dest",))
      for name, args in [
          ("microcode", ("-d", "@172800")),
          ("shebang", ("--date", "2001-09-09 01:46:40.123456789 +0000")),
          ("fixed-utc", ("--date=1970-01-01 00:00:00 UTC",)),
          ("compact", ("-t", "200001010000")),
          ("slash-date", ("--date=1/1/2015",)),
          ("negative-fraction", ("-d@-0.125",)),
      ]),
    Case("gnu", "touch", "configure-reference", ("-mr", "ref", "file"),
         files=(("ref", b"r"), ("file", b"keep")), mtimes_ns=(("ref", 946684800123456789),),
         check_mtimes=("file",)),
    Case("gnu", "touch", "node-install", ("-r", "lock", "-d", "+1 year", "stamp"),
         files=(("lock", b"l"),), mtimes_ns=(("lock", 946684800000000000),),
         check_mtimes=("stamp",)),
    *coreutils("touch", "multiple", ("a", "b", "a")),
    *coreutils("touch", "preserve-data", ("-am", "a", "b"), files=(("a", b"old\0"),)),
    *coreutils("touch", "no-create", ("-c", "absent", "existing"),
               files=(("existing", b"keep"),)),
    *coreutils("touch", "no-parent", ("--no-create", "absent/child")),
    *coreutils("touch", "dash-path", ("--", "-c", "-a")),
    *coreutils("touch", "follow-dangling", ("alias",), links=(("alias", "target"),)),
    *coreutils("touch", "skip-dangling", ("-c", "alias"), links=(("alias", "target"),)),
]
