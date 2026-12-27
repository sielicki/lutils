-- SPDX-License-Identifier: Apache-2.0
/- Parsing and input helpers for small text applets. -/
import Lutils.Shared.Common

namespace Lutils.TextApplet

def run (usage : String) (action : List String → IO UInt32) : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog usage args then return code
  try action args
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog (describeError e)
    return exitFail

structure Args where
  flags : List String := []
  options : List (String × String) := []
  operands : List String := []

def Args.has (args : Args) (flag : String) : Bool := args.flags.contains flag

def Args.get (args : Args) (key defaultValue : String) : String :=
  ((args.options.find? (fun kv => kv.1 == key)).map Prod.snd).getD defaultValue

def natural (s : String) : IO Nat := do
  let some value := s.toNat? | throw (IO.userError s!"invalid number: '{s}'")
  return value

/-- Accept flags and value options, including -w80 and --width=80. -/
def parse (args flags values : List String) : IO Args := do
  let mut result : Args := {}
  let mut rest := args
  while !rest.isEmpty do
    let arg := rest.headD ""
    rest := rest.drop 1
    if arg == "--" then
      return { result with operands := result.operands.reverse ++ rest }
    else if flags.contains arg then
      result := { result with flags := arg :: result.flags }
    else if values.contains arg then
      let value :: more := rest | throw (IO.userError s!"missing value for {arg}")
      rest := more
      result := { result with options := (arg, value) :: result.options }
    else if let some key := values.find? (fun k =>
        arg.startsWith (if k.startsWith "--" then k ++ "=" else k)) then
      let value := arg.drop (key.length + if key.startsWith "--" then 1 else 0)
      result := { result with options := (key, value.copy) :: result.options }
    else if arg.startsWith "-" && arg != "-" then
      throw (IO.userError s!"unsupported option: '{arg}'")
    else
      result := { result with operands := arg :: result.operands }
  return { result with operands := result.operands.reverse }

def readText (operands : List String) : IO String := do
  let mut text := ""
  for file in operandsOrStdin operands do
    text := text ++ (← readOperandText file)
  return text

def spaces (n : Nat) : String := String.ofList (List.replicate n ' ')

def width (args : Args) (fallback : String) : IO Nat := do
  let n ← natural (args.get "-w" (args.get "--width" fallback))
  if n == 0 || n > 1048576 then throw (IO.userError "width out of range")
  return n

end Lutils.TextApplet
