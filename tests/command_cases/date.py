"""UTC calendar boundaries and formatting at fixed Unix timestamps."""

from command_cases import coreutils


CASES = [
    *coreutils("date", "default-single-digit-day", ("-u", "-d", "@946782245")),
    *coreutils("date", "negative-weekday-wrap", ("-u", "-d", "@-432001", "+%a %F %T %s")),
    *coreutils("date", "before-int32-min", ("--utc", "--date=@-2147483649", "+%s %FT%T%z")),
    *coreutils("date", "after-int32-max", ("--utc", "--date=@2147483648", "+%s %FT%T%z")),
    *coreutils("date", "leap-century-end-of-day", ("-u", "-d@951868799", "+%a %b %e %T %Y")),
    *coreutils("date", "common-century-march", ("-u", "-d@4107542400", "+%a %F %T")),
    *coreutils("date", "field-padding", ("-u", "-d", "@3661", "+%Y%m%d [%e] %H%M%S %Z %z")),
    *coreutils("date", "escaped-percent", ("-u", "-d", "@946684799", "+%%F=%F %%T=%T %%%s%%")),
]
