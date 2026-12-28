-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except

namespace Lutils.TextApplet

structure Args where
  flags : List String := []
  options : List (String × String) := []
  operands : List String := []
  deriving DecidableEq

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
    | arg :: rest =>
      if arg == "--" then
        .ok { acc with operands := acc.operands.reverse ++ rest }
      else if flags.contains arg then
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

/-- Bound user-specified page dimensions and padding before rendering. -/
def maxLayoutDimension : Nat := 1_048_576

def parseDimension (value : String) (error : String := "width out of range")
    (minimum : Nat := 1) : Except String Nat :=
  match parseNatural value with
  | .error msg => .error msg
  | .ok n => if minimum ≤ n ∧ n ≤ maxLayoutDimension then .ok n else .error error

theorem parseDimension_bounds (value error : String) (minimum n : Nat)
    (h : parseDimension value error minimum = .ok n) :
    minimum ≤ n ∧ n ≤ maxLayoutDimension := by
  unfold parseDimension at h
  split at h
  · contradiction
  split at h
  next valid =>
    cases h
    exact valid
  next => contradiction

def parseWidth (args : Args) (fallback : String) : Except String Nat :=
  parseDimension (args.get "-w" (args.get "--width" fallback))

/-- The option terminator protects every following word, even another terminator. -/
theorem parseArgs_after_terminator (args flags values : List String) :
    parseArgs ("--" :: args) flags values = .ok { operands := args } := by
  rw [parseArgs, parseArgs.go.eq_def]
  simp

/-- A leading flag takes precedence even when its spelling also accepts a value.
The rest parses unchanged, including any error. Flags are stored newest first. -/
theorem parseArgs_cons_flag (flag : String) (args flags values : List String)
    (hterm : flag ≠ "--") (hflag : flag ∈ flags) :
    parseArgs (flag :: args) flags values =
      (fun a : Args => { a with flags := a.flags ++ [flag] }) <$> parseArgs args flags values := by
  let record := fun a : Args => { a with flags := a.flags ++ [flag] }
  have go (acc : Args) (rest : List String) :
      parseArgs.go flags values (record acc) rest = record <$> parseArgs.go flags values acc rest := by
    fun_induction parseArgs.go flags values acc rest <;>
      rw [parseArgs.go.eq_def] <;>
      simp_all +zetaDelta only [Bool.false_eq_true, ↓reduceIte, List.cons_append,
        Except.map_ok, Except.map_error, ← Option.eq_none_iff_forall_ne_some]
  unfold parseArgs
  rw [parseArgs.go.eq_def]
  simp [hterm, hflag]
  exact go {} args

#guard ((parseArgs ["-w8", "a", "--width=4", "--", "-b"] [] ["-w", "--width"]).toOption.map
  (fun a => (a.operands, a.get "-w" "", a.get "--width" ""))) == some (["a", "-b"], "8", "4")
#guard (parseArgs ["--width"] [] ["--width"]).toOption.isNone
#guard (parseWidth {} "0").toOption.isNone
#guard (parseWidth {} "1048576").toOption == some 1048576
#guard (parseWidth {} "1048577").toOption.isNone

end Lutils.TextApplet
