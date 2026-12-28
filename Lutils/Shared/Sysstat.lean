-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.RoundNearest
import Lutils.Shared.TimeUnits
import Std.Time.Date.PlainDate

namespace Lutils.Sysstat

def reportDate (seconds : Int) : String :=
  let day := Std.Time.PlainDate.ofEpochDay (.ofInt (seconds / Int.ofNat TimeUnits.secondsPerDay))
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  two day.month.val.toNat ++ "/" ++ two day.day.val.toNat ++ "/" ++
    two (day.year.toInt % 100).toNat

def centisecondsPerSecond : Nat := 100
private def percentPerWhole : Nat := 100
private def decimalPlaces : Nat := 2
private def displayScale := 10 ^ decimalPlaces

/-- Scale before rounding so we retain both fractional digits. A zero-length
sample uses a divisor of one, which keeps an idle CPU at 0.00 percent. -/
private def scaledRatio (factor total count : Nat) : Nat :=
  roundNearest (count * (factor * displayScale)) (max 1 total)

/-- CPU ticks as hundredths of a percentage point. -/
def hundredths : Nat → Nat → Nat := scaledRatio percentPerWhole

/-- Disk activity over an interval measured in centiseconds, in hundredths per second. -/
def perSecond : Nat → Nat → Nat := scaledRatio centisecondsPerSecond

def formatRate (width value : Nat) : String :=
  let fraction := padLeft decimalPlaces '0' (toString (value % displayScale))
  padLeft width ' ' (toString (value / displayScale) ++ "." ++ fraction)

/-- The scaled result is within half a unit of the exact percentage. -/
theorem hundredths_error (count : Nat) {total : Nat} (positive : 0 < total) :
    let scaled := hundredths total count * total
    scaled ≤ count * 10000 + total / 2 ∧ count * 10000 ≤ scaled + total / 2 := by
  have bounds := roundNearest_bounds (count * 10000) positive
  have rounded : hundredths total count = roundNearest (count * 10000) total := by
    change roundNearest (count * 10000) (max 1 total) = _
    rw [show max 1 total = total by omega]
  rw [rounded]
  omega

theorem hundredths_le {total count : Nat} (h : count ≤ total) :
    hundredths total count ≤ 10000 := by
  exact roundNearest_le (count * 10000) 10000 (d := max 1 total) (by omega) (by omega)

#guard hundredths 32 1 == 313 && hundredths 33 1 == 303
#guard perSecond 200 3 == 150 && perSecond 0 1 == 10000

end Lutils.Sysstat
