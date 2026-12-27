-- SPDX-License-Identifier: Apache-2.0
/- Common input and diagnostics for read-only Linux applets. -/
import Lutils.Shared.Common

namespace Lutils.Linux

def linuxApplet (usage : String) (run : List String → IO UInt32) : Applet := fun prog args => do
  -- A flag following an operand can belong to a child command (watch).
  if let [_] := args then
    if let some code ← handleMetaFlags prog usage args then return code
  try
    run args
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog e.toString
    return exitFail

def usageError {α : Type} : IO α :=
  throw (IO.userError "invalid arguments (see --help)")

def textAt (path : String) : IO String := do
  return (← IO.FS.readFile path).trimAscii.copy

def kernelValue (key : String) : IO String := textAt ("/proc/sys/kernel/" ++ key)

/-- The native architecture is the first field in Lean's target triple. -/
def architecture : String := (System.Platform.target.splitOn "-").headD System.Platform.target

/-- /proc files such as status, cpuinfo and meminfo use key: value lines. -/
def field? (lines : List String) (key : String) : Option String := do
  for line in lines do
    let parts := line.splitOn ":"
    if (parts.headD "").trimAscii.copy == key then
      return (":".intercalate parts.tail).trimAscii.copy
  none

def field (lines : List String) (key : String) : IO String := do
  let some value := field? lines key | throw (IO.userError s!"missing field: {key}")
  return value

def number (s : String) : IO Nat := do
  let some n := s.toNat? | throw (IO.userError s!"invalid number: {s}")
  return n

def rows (path : String) : IO (List String) := do
  return (linesOf (← IO.FS.readFile path)).1

def entries (path : String) : IO (List String) := do
  return ((← System.FilePath.readDir path).toList.map (·.fileName)).mergeSort

end Lutils.Linux
