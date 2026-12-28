-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TimeUnits
import Lutils.Shared.UnixTime

namespace Lutils

open Std.Time TimeUnits

private abbrev nanosDigits : Nat := 9

/-- Limit the padding a single %N directive can request. -/
private def maxNanosWidth : Nat := 1024

private abbrev daysPerWeek : Nat := 7

/-- Unix day zero was Thursday, with Sunday numbered zero. Take the
remainder before converting to Nat so weekdays wrap before the epoch. -/
private def weekdayIndex (day : Int) : Fin daysPerWeek :=
  let epochThursday : Int := 4
  ⟨((day + epochThursday) % daysPerWeek).toNat, by unfold daysPerWeek; omega⟩

private theorem weekdayIndex_periodic (day : Int) :
    weekdayIndex (day + 7) = weekdayIndex day := by
  apply Fin.ext
  dsimp only [weekdayIndex, daysPerWeek]
  omega

private def weekdayName (day : Int) : String :=
  ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].get (weekdayIndex day)

private def formatNanos (nanos : String) (width : Nat) : String :=
  (nanos.take width).copy ++ String.ofList (List.replicate (width - nanosDigits) '0')

/-- Starting with nine nanosecond digits, both truncation and zero extension
give exactly the requested precision. -/
theorem formatNanos_length (nanos : String) (width : Nat) (h : nanos.length = 9) :
    (formatNanos nanos width).length = width := by
  unfold formatNanos nanosDigits
  rw [String.length_append, ← String.length_toList, String.toList_copy_take,
    List.length_take, String.length_toList, h, String.length_ofList, List.length_replicate]
  omega

def formatDate (seconds : Int) (nanos format : String) : Except String String := do
  let day := seconds / secondsPerDay
  let date := PlainDate.ofEpochDay (.ofInt day)
  let year := padLeft 4 '0' (toString date.year.toInt)
  let month := padLeft 2 '0' (toString date.month.val)
  let dom := padLeft 2 '0' (toString date.day.val)
  let clock := Calendar.clock seconds
  let mut percent := false
  let mut digits := ""
  let mut out := ""
  for c in format.toList do
    if !percent then
      if c == '%' then percent := true else out := out.push c
      continue
    if c.isDigit then
      digits := digits.push c
      continue
    percent := false
    if !digits.isEmpty && c != 'N' then throw "unsupported field width"
    let value ← match c with
      | '%' => pure "%"
      | 'N' =>
          let width := digits.toNat?.getD nanosDigits
          if width > maxNanosWidth then throw "field width out of range"
          pure (formatNanos nanos width)
      | 'Y' => pure year
      | 'm' => pure month
      | 'd' => pure dom
      | 'H' => pure (padLeft 2 '0' (toString clock.hour.val))
      | 'M' => pure (padLeft 2 '0' (toString clock.minute.val))
      | 'S' => pure (padLeft 2 '0' (toString clock.second.val))
      | 's' => pure (toString seconds)
      | 'F' => pure (year ++ "-" ++ month ++ "-" ++ dom)
      | 'T' => pure clock.render
      | 'Z' => pure "UTC"
      | 'z' => pure "+0000"
      | 'a' => pure (weekdayName day)
      | 'b' => pure ((Calendar.monthName date.month.val.toNat).take 3).copy
      | 'e' => pure (padLeft 2 ' ' (toString date.day.val))
      | _ => throw s!"unsupported format: %{c}"
    digits := ""
    out := out ++ value
  if percent then out := out.push '%'
  return out

/-- Render a normalized timestamp, retaining leading fractional zeros. -/
def formatTimestamp (seconds : Int) (nanos : Fin nanosPerSecond) (format : String) :
    Except String String :=
  formatDate seconds (padLeft nanosDigits '0' (toString nanos.val)) format

/-- Format errors depend only on the directives. Check a built-in format
at the epoch during expansion and emit the original literal. -/
scoped macro "dateFormat% " fmt:str : term =>
  match formatTimestamp 0 0 fmt.getString with
  | .ok _ => `($fmt:str)
  | .error msg => Lean.Macro.throwErrorAt fmt msg

/-- error: field width out of range -/
#guard_msgs in
example := dateFormat% "%T.%1025N"

#guard (formatTimestamp (-345601) 7 "%a %T.%N").toOption == some "Sat 23:59:59.000000007"
#guard (formatTimestamp 0 0 "%1024N").toOption.map String.length == some 1024
#guard (formatDate (-1) "999000000" "%F %T.%3N").toOption == some "1969-12-31 23:59:59.999"
#guard (formatDate 0 "" "%a %b %e %T %Z %Y").toOption == some "Thu Jan  1 00:00:00 UTC 1970"
#guard (formatDate 951782400 "" "%F %H:%M:%S").toOption == some "2000-02-29 00:00:00"
#guard (formatDate 0 "123456789" "%% %12N").toOption == some "% 123456789000"
#guard (formatDate 0 "" "%1025N").toOption.isNone
#guard (formatDate 0 "" "%2H").toOption.isNone

end Lutils
