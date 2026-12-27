-- SPDX-License-Identifier: Apache-2.0
/- Parsing and input helpers for small text applets. -/
import Lutils.Shared.Common
import Lutils.Shared.TextArgs

namespace Lutils.TextApplet

def run (usage : String) (action : List String → IO UInt32) : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog usage args then return code
  try action args
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog (describeError e)
    return exitFail

-- Compatibility for applets that still parse directly in their IO action.
-- New parsers compose parseArgs, parseNatural and parseWidth in Except.
def parse (args flags values : List String) : IO Args := IO.ofExcept (parseArgs args flags values)

def natural (s : String) : IO Nat := IO.ofExcept (parseNatural s)

def width (args : Args) (fallback : String) : IO Nat := IO.ofExcept (parseWidth args fallback)

def readText (operands : List String) : IO String := do
  let mut text := ""
  for file in operandsOrStdin operands do
    text := text ++ (← readOperandText file)
  return text

def spaces (n : Nat) : String := String.ofList (List.replicate n ' ')

end Lutils.TextApplet
