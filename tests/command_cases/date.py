# SPDX-License-Identifier: Apache-2.0
"""UTC calendar boundaries and formatting at fixed Unix timestamps."""

from command_cases import coreutils
from corpus import Case


CASES = [
    *coreutils("date", "epoch-milliseconds", ("-u", "-d", "@1672531200", "+%s%3N")),
    *coreutils("date", "fractional", ("-d", "@-0.25", "+%s %3N %6N %N")),
    *coreutils("date", "borrow-nanosecond", ("-d", "@-0.000000001", "+%s %N")),
    *coreutils("date", "leap-offset", ("-u", "-d", "2000-02-29T23:59:59.75-0130", "+%F %T.%N")),
    *coreutils("date", "docker-created", ("-Iseconds", "-d", "1970-01-01T00:00:01Z")),
    *coreutils("date", "iso-offset", ("-Iseconds", "-d", "2024-03-01T00:00:00+01:00")),
    *coreutils("date", "default-single-digit-day", ("-u", "-d", "@946782245")),
    *coreutils("date", "negative-weekday-wrap", ("-u", "-d", "@-432001", "+%a %F %T %s")),
    *coreutils("date", "before-int32-min", ("--utc", "--date=@-2147483649", "+%s %FT%T%z")),
    *coreutils("date", "after-int32-max", ("--utc", "--date=@2147483648", "+%s %FT%T%z")),
    *coreutils("date", "leap-century-end-of-day", ("-u", "-d@951868799", "+%a %b %e %T %Y")),
    *coreutils("date", "common-century-march", ("-u", "-d@4107542400", "+%a %F %T")),
    *coreutils("date", "field-padding", ("-u", "-d", "@3661", "+%Y%m%d [%e] %H%M%S %Z %z")),
    *coreutils("date", "escaped-percent", ("-u", "-d", "@946684799", "+%%F=%F %%T=%T %%%s%%")),
    Case("gnu", "date", "email", ("-u", "-d", "@0", "-R")),
    Case("gnu", "date", "email-override", ("-I", "--rfc-email", "--date=@-1")),
    Case("gnu", "date", "rfc-seconds", ("-u", "-d", "@0", "--rfc-3339=seconds")),
    Case("gnu", "date", "rfc-nanos", ("-ud@-0.125", "--rfc-3339", "ns")),
    Case("gnu", "date", "rfc-date", ("-uR", "--rfc-3339=date", "-d@1")),
    *(Case("gnu", "date", f"iso-{fmt}", ("-u", "-d", "@3661.125", "-I" + fmt))
      for fmt in ("date", "hours", "minutes", "ns")),
    Case("gnu", "date", "next-day", ("-u", "-d", "2020-01-01 +1 day", "+%F")),
    Case("gnu", "date", "previous-leap-day", ("-d", "2020-03-01 -1 day", "+%F")),
    Case("gnu", "date", "leap-rollover", ("--date=2020-02-29 +1 year", "-I")),
    Case("gnu", "date", "reference", ("-u", "-r", "src", "+%s"),
         files=(("src", b""),), mtimes_ns=(("src", 1600000000000000000),)),
    Case("gnu", "date", "reference-symlink", ("--reference=link", "+%s.%N"),
         files=(("src", b"data"),), links=(("link", "src"),),
         mtimes_ns=(("src", 946684800123456789),), check_mtimes=("src",)),
    Case("gnu", "date", "file", ("-u", "-f", "dates", "+%F"),
         files=(("dates", b"@0\n@86400\n"),)),
    Case("gnu", "date", "stdin-continued", ("--file=-", "+%s.%N"),
         stdin=b"@-0.123\ninvalid\n2000-01-01"),
    Case("gnu", "date", "empty-file", ("-fdates", "-I"), files=(("dates", b""),)),
    Case("gnu", "date", "midnight", ("-f", "-", "+%T.%N"), stdin=b"\n"),
    Case("gnu", "date", "conflicting-sources", ("-r", "missing", "--date=@0")),
    Case("gnu", "date", "conflicting-formats", ("-R", "-d@0", "+%F")),
]
