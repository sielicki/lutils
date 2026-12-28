-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TimeUnits
import Lutils.Shared.UnixTime

namespace Lutils.Touch
open Lutils.TimeUnits

inductive Adjustment where
  | seconds (amount : Int)
  | years (amount : Int)

private def maxAdjustment : Nat := 100000

def adjustment (date : String) : Option Adjustment := do
  let input := if date.startsWith "now " then (date.drop 4).copy else date
  let [number, unit] := input.splitOn " " | none
  let amount ← (if number.startsWith "+" then (number.drop 1).copy else number).toInt?
  guard (amount.natAbs ≤ maxAdjustment)
  match unit with
  | "year" | "years" => some (.years amount)
  | "day" | "days" => some (.seconds (amount * secondsPerDay))
  | "hour" | "hours" => some (.seconds (amount * secondsPerHour))
  | _ => none

/-- Change the whole seconds only. The fractional part is already normalized. -/
def atSecond (stamp : UnixTime) (seconds : Int) : Option UnixTime :=
  UnixTime.ofNanos? (seconds * nanosPerSecond + stamp.nanos.val)

theorem atSecond_exact (stamp result : UnixTime) (seconds : Int)
    (h : atSecond stamp seconds = some result) :
    result.seconds = seconds ∧ result.nanos = stamp.nanos := by
  have exactTime := UnixTime.ofNanos_exact (seconds * nanosPerSecond + stamp.nanos.val) result h
  have bound := stamp.nanos.isLt
  have resultBound := result.nanos.isLt
  unfold nanosPerSecond at bound resultBound exactTime
  constructor
  · omega
  · apply Fin.ext
    omega

theorem atSecond_self (stamp : UnixTime) : atSecond stamp stamp.seconds = some stamp :=
  UnixTime.ofNanos_toNanos stamp

def shiftTime (change : Adjustment) (stamp : UnixTime) : Except String UnixTime := do
  let seconds ← match change with
    | .seconds amount => pure (stamp.seconds + amount)
    | .years amount => do
      let day := Std.Time.PlainDate.ofEpochDay (.ofInt (stamp.seconds / secondsPerDay))
      -- Start at day one so a leap day rolls forward in a common year.
      let year := day.year.toInt + amount
      let some first := Std.Time.PlainDate.ofYearMonthDay? (.ofInt year) day.month (.ofNat 1)
        | throw "invalid year"
      let epochDay := first.toEpochDay.toInt + day.day.val - 1
      pure (epochDay * secondsPerDay + stamp.seconds % secondsPerDay)
  let some result := atSecond stamp seconds
    | throw "timestamp out of range"
  return result

def fromFileTime (t : IO.FS.SystemTime) : Except String UnixTime := do
  let some stamp := UnixTime.ofNanos? (t.sec * nanosPerSecond + t.nsec.toNat)
    | throw "reference timestamp out of range"
  return stamp

private def shiftedNanos (input : String) (change : Adjustment) : Option Int := do
  let .fixed stamp ← (UnixTime.parse input).toOption | none
  return (← (shiftTime change stamp).toOption).toNanos

#guard shiftedNanos "@0.5" (.seconds (-1)) == some (-500000000)
#guard shiftedNanos "@-0.000000001" (.seconds 1) == some 999999999
#guard shiftedNanos "@9223372036854775807" (.seconds 1) == none
#guard shiftedNanos "2020-02-29T12:34:56.75Z" (.years 1) ==
  some 1614602096750000000  -- 2021-03-01T12:34:56.75Z
#guard (adjustment "now +100001 days").isNone
#guard match adjustment "-100000 hours" with
  | some (.seconds amount) => amount == -360000000
  | _ => false

end Lutils.Touch
