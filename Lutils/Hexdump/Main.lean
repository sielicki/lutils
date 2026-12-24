/- hexdump utility implementation. -/
import Lutils.Shared.Dump

namespace Lutils

def runHexdump : Applet := TextApplet.run "hexdump [-C|-b|-x] [-v] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-C", "-b", "-x", "-v"] []
  let style := if opts.has "-C" then Dump.Style.canonical
               else if opts.has "-b" then .octBytes else .hexWords
  Dump.display opts.operands style .hex (opts.has "-v")
  return exitOk

/-- Multicall registration for `hexdump`. -/
abbrev HexdumpApplet := AppletTag "hexdump" runHexdump

end Lutils
