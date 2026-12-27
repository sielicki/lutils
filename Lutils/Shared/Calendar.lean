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

/-- UTC file timestamps used by stat and unified diff headers. -/
def fileTime (time : IO.FS.SystemTime) : String :=
  let day := Std.Time.PlainDate.ofEpochDay (.ofInt (time.sec / 86400))
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  let date := padLeft 4 '0' (toString day.year.toInt) ++ "-" ++
    padLeft 2 '0' (toString day.month.val) ++ "-" ++ padLeft 2 '0' (toString day.day.val)
  let sec := (time.sec % 86400).toNat
  let clock := two (sec / 3600) ++ ":" ++ two (sec / 60 % 60) ++ ":" ++ two (sec % 60)
  date ++ " " ++ clock ++ "." ++ padLeft 9 '0' (toString time.nsec) ++ " +0000"

end Lutils.Calendar
