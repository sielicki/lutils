-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Std.Time.DateTime.Timestamp
import Std.Time.Date.PlainDate

namespace Lutils.Calendar

def now : IO Int := do
  return (← Std.Time.Timestamp.now).toSecondsSinceUnixEpoch.toInt

def monthName (month : Nat) : String :=
  (["January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December"][month - 1]?).getD ""

structure Clock where
  hour : Fin 24
  minute : Fin 60
  second : Fin 60

/-- Euclidean division keeps pre-epoch time within the same UTC day. -/
def clock (seconds : Int) : Clock :=
  ⟨⟨(seconds / 3600 % 24).toNat, by omega⟩,
   ⟨(seconds / 60 % 60).toNat, by omega⟩,
   ⟨(seconds % 60).toNat, by omega⟩⟩

theorem clock_exact (seconds : Int) :
    let t := clock seconds
    seconds / 86400 * 86400 + t.hour.val * 3600 + t.minute.val * 60 + t.second.val = seconds := by
  dsimp [clock]
  omega

def Clock.render (t : Clock) : String :=
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  two t.hour.val ++ ":" ++ two t.minute.val ++ ":" ++ two t.second.val

/-- UTC file timestamps used by stat and unified diff headers. -/
def fileTime (time : IO.FS.SystemTime) : String :=
  let day := Std.Time.PlainDate.ofEpochDay (.ofInt (time.sec / 86400))
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  let date := padLeft 4 '0' (toString day.year.toInt) ++ "-" ++
    padLeft 2 '0' (toString day.month.val) ++ "-" ++ padLeft 2 '0' (toString day.day.val)
  date ++ " " ++ (clock time.sec).render ++ "." ++ padLeft 9 '0' (toString time.nsec) ++ " +0000"

end Lutils.Calendar
