-- SPDX-License-Identifier: Apache-2.0
/- factor utility implementation. -/
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet
import Lutils.Uniq.Runs

namespace Lutils

open scoped TextApplet in
private def parseFactor (args : List String) : Except String (Bool × List String) := do
  let opts ← cli% args ["-h", "--exponents"]
  return (!opts.flags.isEmpty, opts.operands)

/-- The two spellings agree on operands, option termination and parse errors. -/
private theorem parseFactor_aliases (args : List String) :
    parseFactor ("-h" :: args) = parseFactor ("--exponents" :: args) := by
  unfold parseFactor
  rw [TextApplet.parseArgs_cons_flag "-h" args ["-h", "--exponents"] [] (by decide) (by simp),
      TextApplet.parseArgs_cons_flag "--exponents" args ["-h", "--exponents"] []
        (by decide) (by simp)]
  cases TextApplet.parseArgs args ["-h", "--exponents"] [] with
  | error => rfl
  | ok opts =>
    rcases opts with ⟨flags, _, _⟩
    cases flags <;> rfl

private def renderFactors (terms : List Nat) (exponents : Bool) : String :=
  if exponents then
    String.join ((Uniq.runs id terms).map fun
      | [] => ""
      | [p] => s!" {p}"
      | p :: rest => s!" {p}^{rest.length + 1}")
  else
    String.join (terms.map fun p => s!" {p}")

/-- Trial division for unsigned 32-bit operands. -/
private def factorLine (n : Nat) (exponents : Bool) : String := Id.run do
  let mut rest := n
  let mut divisor := 2
  let mut terms : Array Nat := #[]
  while divisor * divisor ≤ rest do
    if rest % divisor == 0 then
      terms := terms.push divisor
      rest := rest / divisor
    else
      divisor := divisor + 1
  if rest > 1 then terms := terms.push rest
  return s!"{n}:{renderFactors terms.toList exponents}\n"

#guard parseFactor ["--", "-h"] = .ok (false, ["-h"])
#guard parseFactor ["-h", "--exponents", "12"] = .ok (true, ["12"])
#guard factorLine 12 false == "12: 2 2 3\n"
#guard factorLine 3000 true == "3000: 2^3 3 5^3\n"
#guard factorLine 1 true == "1:\n"

def runFactor : Applet := TextApplet.run "factor [-h|--exponents] [NUMBER]..." fun args => do
  let (exponents, operands) ← IO.ofExcept (parseFactor args)
  let numbers ← if operands.isEmpty then wordsOf <$> readStdinText else pure operands
  for s in numbers do
    let n ← TextApplet.natural s
    if n > 4294967295 then throw (IO.userError "number exceeds the 32-bit range")
    putStr (factorLine n exponents)
  return exitOk

/-- Standalone entry point for `factor`. -/
abbrev FactorApplet := AppletTag "factor" runFactor

end Lutils
