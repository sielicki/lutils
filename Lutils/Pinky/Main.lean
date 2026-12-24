/- pinky utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runPinky : Applet := command "pinky [-s] [USER...] | -l USER..." fun args => do
  if args.head? == some "-l" then
    if args.length == 1 then invalid "expected user name"
    for user in args.drop 1 do IO.println (← accountInfo user)
  else
    let names := if args.head? == some "-s" then args.drop 1 else args
    IO.println "Login\tTTY\tLogin time\tHost"
    for row in ← sessions [] false do
      if names.isEmpty || names.contains ((row.splitOn "\t").headD "") then IO.println row

/-- Multicall registration for `pinky`. -/
abbrev PinkyApplet := AppletTag "pinky" runPinky

end Lutils
