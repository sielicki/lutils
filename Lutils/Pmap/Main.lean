-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.ByteUnits
import Lutils.Shared.Hex
import Lutils.Shared.Linux
import Lutils.Shared.ProcessId

namespace Lutils

open Linux

namespace Pmap

private def mapAddress (hex : String) : Except String Nat := do
  let some value := Hex.parseLower? hex | throw "invalid mapping address"
  return value

def addRange (total lo hi : Nat) : Nat := total + (hi - lo)

/-- Splitting a mapping into adjacent half-open ranges preserves the byte total. -/
theorem addRange_split (total lo mid hi : Nat) (left : lo ≤ mid) (right : mid ≤ hi) :
    addRange (addRange total lo mid) mid hi = addRange total lo hi := by
  unfold addRange
  omega

def addRow (total : Nat) (line : String) : Except String Nat := do
  let range := (line.splitOn " ").headD ""
  let [lo, hi] := range.splitOn "-" | throw "invalid mapping range"
  let stop ← mapAddress hi
  return addRange total (← mapAddress lo) stop

private def totalWidth := 16

def totalLine (bytes : Nat) : String :=
  let kib := bytes / ByteUnits.bytesPerKiB
  s!" total {padLeft totalWidth ' ' (toString kib)}K"

#guard ["00a0-02a0 rw-p 0000 /a-b", "02a0-04a0 r--p"].foldlM addRow 0 = .ok 1024
#guard addRow 7 "20-10" = .ok 7
#guard addRow 0 "1-2-3 rw-p" = .error "invalid mapping range"
#guard addRow 0 "FF-100" = .error "invalid mapping address"
#guard totalLine 2047 == " total                1K"
#guard totalLine 2048 == " total                2K"

end Pmap

private def pmapPid (arg : String) : IO Nat := do
  if arg == "self" then return (← IO.Process.getPID).toNat
  let pid ← number arg
  unless ProcessId.valid pid do usageError
  return pid

private def readProcessMaps (pid : Nat) : IO (Option (String × List String)) := do
  try
    let name ← textAt s!"/proc/{pid}/comm"
    let maps ← rows s!"/proc/{pid}/maps"
    return some (name, maps)
  catch e =>
    if let .noFileOrDirectory .. := e then return none
    throw e

-- procps reports missing processes only through the final status.
private def missingProcessStatus : UInt32 := 42

/-- List mappings for each PID or self. Use -q or --quiet to omit each mapped size total. -/
def runPmap : Applet := linuxApplet "pmap [-q|--quiet] PID|self..." fun args => do
  let (flags, operands) := args.partition fun arg => arg == "-q" || arg == "--quiet"
  if operands.isEmpty then usageError
  let pids ← operands.mapM pmapPid
  let mut status := exitOk
  for pid in pids do
    let some (name, maps) ← readProcessMaps pid | do
      status := missingProcessStatus
      continue
    IO.println s!"{pid}: {name}"
    let mut total := 0
    for line in maps do
      IO.println line
      if flags.isEmpty then total ← IO.ofExcept (Pmap.addRow total line)
    if flags.isEmpty then IO.println (Pmap.totalLine total)
  return status

abbrev PmapApplet := AppletTag "pmap" runPmap

end Lutils
