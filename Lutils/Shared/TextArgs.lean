-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.TextApplet

structure Args where
  flags : List String := []
  options : List (String × String) := []
  operands : List String := []

def Args.has (args : Args) (flag : String) : Bool := args.flags.contains flag

def Args.get (args : Args) (key defaultValue : String) : String :=
  ((args.options.find? (fun kv => kv.1 == key)).map Prod.snd).getD defaultValue

def parseNatural (s : String) : Except String Nat := do
  let some value := s.toNat? | throw s!"invalid number: '{s}'"
  return value

/-- Accept flags and value options, including -w80 and --width=80. -/
def parseArgs (args flags values : List String) : Except String Args :=
  go {} args
where
  go (acc : Args) : List String → Except String Args
    | [] => .ok { acc with operands := acc.operands.reverse }
    | "--" :: rest => .ok { acc with operands := acc.operands.reverse ++ rest }
    | arg :: rest =>
      if flags.contains arg then
        go { acc with flags := arg :: acc.flags } rest
      else if values.contains arg then
        match rest with
        | [] => .error s!"missing value for {arg}"
        | value :: more => go { acc with options := (arg, value) :: acc.options } more
      else if let some key := values.find? (fun k =>
          arg.startsWith (if k.startsWith "--" then k ++ "=" else k)) then
        let value := arg.drop (key.length + if key.startsWith "--" then 1 else 0)
        go { acc with options := (key, value.copy) :: acc.options } rest
      else if arg.startsWith "-" && arg != "-" then
        .error s!"unsupported option: '{arg}'"
      else
        go { acc with operands := arg :: acc.operands } rest

def parseWidth (args : Args) (fallback : String) : Except String Nat := do
  let n ← parseNatural (args.get "-w" (args.get "--width" fallback))
  if n == 0 || n > 1048576 then throw "width out of range"
  return n

end Lutils.TextApplet
