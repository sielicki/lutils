-- SPDX-License-Identifier: Apache-2.0
/- factor utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

/-- Trial division for unsigned 32-bit operands. -/
private def factorLine (n : Nat) : String := Id.run do
  let mut rest := n
  let mut divisor := 2
  let mut line := s!"{n}:"
  while divisor * divisor ≤ rest do
    if rest % divisor == 0 then
      line := line ++ s!" {divisor}"
      rest := rest / divisor
    else
      divisor := divisor + 1
  if rest > 1 then line := line ++ s!" {rest}"
  return line ++ "\n"

def runFactor : Applet := TextApplet.run "factor [NUMBER]..." fun args => do
  let parsed ← TextApplet.parse args [] []
  let numbers ← if parsed.operands.isEmpty then wordsOf <$> readStdinText else pure parsed.operands
  for s in numbers do
    let n ← TextApplet.natural s
    if n > 4294967295 then throw (IO.userError "number exceeds the 32-bit range")
    putStr (factorLine n)
  return exitOk

/-- Standalone entry point for `factor`. -/
abbrev FactorApplet := AppletTag "factor" runFactor

end Lutils
