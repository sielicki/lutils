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

def requireField (lines : List String) (key : String) : Except String String :=
  match field? lines key with
  | some value => .ok value
  | none => .error s!"missing field: {key}"

def parseNumber (s : String) : Except String Nat :=
  match s.toNat? with
  | some n => .ok n
  | none => .error s!"invalid number: {s}"

theorem requireField_toOption (lines : List String) (key : String) :
    (requireField lines key).toOption = field? lines key := by
  unfold requireField
  cases field? lines key <;> rfl

theorem parseNumber_toOption (s : String) : (parseNumber s).toOption = s.toNat? := by
  unfold parseNumber
  cases s.toNat? <;> rfl

#guard (requireField [" Name : a:b ", "Name: c"] "Name").toOption == some "a:b"
#guard (requireField ["Name:"] "Name").toOption == some ""
#guard match requireField ["VmSize: 1"] "VmRSS" with
  | .error msg => msg == "missing field: VmRSS"
  | .ok _ => false
#guard (parseNumber "0012").toOption == some 12
#guard match parseNumber "2k" with
  | .error msg => msg == "invalid number: 2k"
  | .ok _ => false

-- Preserve the IO interfaces while applets move parsing out of their read loops.
def field (lines : List String) (key : String) : IO String := IO.ofExcept (requireField lines key)

def number (s : String) : IO Nat := IO.ofExcept (parseNumber s)

def rows (path : String) : IO (List String) := do
  return (linesOf (← IO.FS.readFile path)).1

def entries (path : String) : IO (List String) := do
  return ((← System.FilePath.readDir path).toList.map (·.fileName)).mergeSort

end Lutils.Linux
