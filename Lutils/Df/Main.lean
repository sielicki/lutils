/- df utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runDf : Applet := command "df [-k] [PATH...]" fun args => do
  let paths := if args.head? == some "-k" then args.drop 1 else args
  IO.println "1K-blocks Used Available Use% File"
  forPaths (if paths.isEmpty then ["."] else paths) fun path => do
    let [unit, total, free, avail] := (← fsInfo path).splitOn " " |>.filterMap String.toNat?
      | invalid "invalid filesystem statistics"
    let used := total - free
    let percent := (100 * used + used + avail - 1) / (used + avail)
    IO.println s!"{total * unit / 1024} {used * unit / 1024} {avail * unit / 1024} {percent}% {path}"

/-- Multicall registration for `df`. -/
abbrev DfApplet := AppletTag "df" runDf

end Lutils
