/- users utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runUsers : Applet := command "users [FILE]" fun args => do
  let rows ← sessions args false
  let names := rows.filterMap fun row => (row.splitOn "\t").head?
  if !names.isEmpty then IO.println (" ".intercalate (names.mergeSort (· ≤ ·)))

/-- Multicall registration for `users`. -/
abbrev UsersApplet := AppletTag "users" runUsers

end Lutils
