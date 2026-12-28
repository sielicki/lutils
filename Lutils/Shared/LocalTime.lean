-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

/-- Host-local civil time, with a calendar year and a one-based month. -/
structure LocalTime where
  year : Int
  month : Nat
  day : Nat
  hour : Nat
  minute : Nat
  second : Nat

namespace LocalTime

-- The host supplies the applicable TZ and daylight-saving rules.
@[extern "lu_local_time"] private opaque fields (seconds : Int64) : IO LocalTime

/-- POSIX `tm_year` counts years from 1900 and can be negative. -/
private def tmYearOrigin : Int := 1900

/-- Convert the relative year and zero-based month from `struct tm` once
at the boundary. All remaining fields already use civil time conventions. -/
private def fromFields (t : LocalTime) : LocalTime :=
  { t with year := tmYearOrigin + t.year, month := t.month.succ }

def ofSeconds (seconds : Int64) : IO LocalTime :=
  fromFields <$> fields seconds

/-- Page headers and login records display local time to the minute. -/
def render (t : LocalTime) : String :=
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  s!"{t.year}-{two t.month}-{two t.day} {two t.hour}:{two t.minute}"

#guard render (fromFields ⟨-1, 0, 1, 0, 0, 0⟩) == "1899-01-01 00:00"
#guard render (fromFields ⟨69, 11, 31, 23, 59, 59⟩) == "1969-12-31 23:59"
#guard render (fromFields ⟨124, 1, 29, 0, 3, 7⟩) == "2024-02-29 00:03"

end LocalTime
end Lutils
