-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.TimeUnits

/- POSIX time counts fixed-length days and omits leap seconds. -/
abbrev secondsPerMinute : Nat := 60
abbrev minutesPerHour : Nat := 60
abbrev hoursPerDay : Nat := 24
abbrev secondsPerHour : Nat := 3_600
abbrev secondsPerDay : Nat := 86_400

abbrev millisPerSecond : Nat := 1_000
abbrev microsPerSecond : Nat := 1_000_000
abbrev nanosPerSecond : Nat := 1_000_000_000

theorem secondsPerHour_eq : secondsPerHour = minutesPerHour * secondsPerMinute := rfl
theorem secondsPerDay_eq : secondsPerDay = hoursPerDay * secondsPerHour := rfl

end Lutils.TimeUnits
