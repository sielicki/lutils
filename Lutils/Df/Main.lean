-- SPDX-License-Identifier: Apache-2.0
/- df utility. -/
import Lutils.Shared.ByteUnits
import Lutils.Shared.Common
import Lutils.Shared.RoundUp

namespace Lutils
namespace Df

structure Stats where
  unit : Nat
  total : Nat
  free : Nat
  available : Nat

@[extern "lu_statvfs"] opaque fsInfo (path : @& String) : IO Stats

def percent (used available : Nat) : Nat :=
  ceilDiv (100 * used) (used + available)

/-- Report the smallest whole percentage covering the used blocks. -/
theorem percent_lt_succ_iff (used available limit : Nat) (h : 0 < used + available) :
    percent used available < limit + 1 ↔ 100 * used ≤ limit * (used + available) :=
  ceilDiv_lt_succ_iff (100 * used) limit h

def row (path : String) (stats : Stats) : String :=
  let used := stats.total - stats.free
  let kib := fun (n : Nat) => n * stats.unit / ByteUnits.bytesPerKiB
  s!"{kib stats.total} {kib used} {kib stats.available} {percent used stats.available}% {path}"

#guard row "a b" ⟨4096, 5, 4, 2⟩ == "20 4 8 34% a b"
#guard row "/" ⟨512, 5, 1, 0⟩ == "2 2 0 100% /"
#guard row "." ⟨1024, 0, 0, 0⟩ == "0 0 0 0% ."

end Df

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
      let row := Df.row path (← Df.fsInfo path)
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
