-- SPDX-License-Identifier: Apache-2.0
/- numfmt utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

private def formatUnit (unit : String) (n : Nat) : IO String := do
  if unit == "none" then return toString n
  unless ["si", "iec", "iec-i"].contains unit do
    throw (IO.userError s!"unsupported unit: {unit}")
  let base := if unit == "si" then 1000 else 1024
  let units := if unit == "si" then #["k", "M", "G", "T", "P", "E"]
               else #["K", "M", "G", "T", "P", "E"]
  let mut scale := 1
  let mut suffix := ""
  for symbol in units do
    if n < scale * base then break
    scale := scale * base
    suffix := symbol
  if scale == 1 then return toString n
  if unit == "iec-i" then suffix := suffix ++ "i"
  let tenths := (10 * n + scale - 1) / scale
  if tenths < 100 then return s!"{tenths / 10}.{tenths % 10}{suffix}"
  return toString ((n + scale - 1) / scale) ++ suffix

def runNumfmt : Applet := TextApplet.run "numfmt [--to=UNIT] [NUMBER]..." fun args => do
  let opts ← TextApplet.parse args [] ["--to", "--suffix"]
  let values ← if opts.operands.isEmpty then wordsOf <$> readStdinText else pure opts.operands
  for s in values do
    let formatted ← formatUnit (opts.get "--to" "none") (← TextApplet.natural s)
    putStr (formatted ++ opts.get "--suffix" "" ++ "\n")
  return exitOk

/-- Standalone entry point for `numfmt`. -/
abbrev NumfmtApplet := AppletTag "numfmt" runNumfmt

end Lutils
