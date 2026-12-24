/- [ utility implementation. -/
import Lutils.Test.Main

namespace Lutils

def runBracket : Applet := fun prog args => do
  match args.reverse with
  | "]" :: rest => runTest prog rest.reverse
  | _ =>
      reportError prog "missing ']'"
      return exitUsage

/-- Multicall registration for `[`. -/
abbrev BracketApplet := AppletTag "[" runBracket

end Lutils
