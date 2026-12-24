import Lutils.Shared.TextApplet
import Std.Time.DateTime.Timestamp
import Std.Time.Date.PlainDate

namespace Lutils.Calendar

def now : IO Int := do
  return (← Std.Time.Timestamp.now).toSecondsSinceUnixEpoch.toInt

def monthName (month : Nat) : String :=
  (["January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December"][month - 1]?).getD ""

end Lutils.Calendar
