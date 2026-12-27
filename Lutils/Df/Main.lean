-- SPDX-License-Identifier: Apache-2.0
/- df utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def dfRow (path : String) : IO String := do
  let [unit, total, free, avail] := (← fsInfo path).splitOn " " |>.filterMap String.toNat?
    | invalid "invalid filesystem statistics"
  let used := total - free
  let percent := (100 * used + used + avail - 1) / (used + avail)
  return s!"{total * unit / 1024} {used * unit / 1024} {avail * unit / 1024} {percent}% {path}"

def runDf : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "df [-k] [PATH...]" (args.take 1) then return code
  let args := if args.head? == some "-k" then args.drop 1 else args
  let (before, after) := splitDoubleDash args
  if before.any (fun p => p.startsWith "-" && p != "-") then
    reportError prog "unsupported option"
    return exitFail
  let paths := before ++ after
  let mut status := exitOk
  let mut first := true
  for path in (if paths.isEmpty then ["."] else paths) do
    try
      let row ← dfRow path
      if first then
        IO.println "1K-blocks Used Available Use% File"
        first := false
      IO.println row
    catch e =>
      reportFileError prog path e
      status := exitFail
  return status

/-- Standalone entry point for `df`. -/
abbrev DfApplet := AppletTag "df" runDf

end Lutils
