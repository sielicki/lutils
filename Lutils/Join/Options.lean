-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli

namespace Lutils.Join

open TextApplet

inductive Column where
  | key
  | left (field : Nat)
  | right (field : Nat)
  deriving BEq

inductive Format where
  | natural
  | autoWidth
  | selected (columns : List Column)
  deriving BEq

inductive OrderMode where
  | normal | check | ignore
  deriving BEq

structure Options where
  first : String
  second : String
  sep : String
  leftField : Nat
  rightField : Nat
  unpairedLeft : Bool := false
  unpairedRight : Bool := false
  paired : Bool := true
  header : Bool := false
  filler : String := ""
  format : Format := .natural
  order : OrderMode := .normal

private def column (s : String) : Except String Column := do
  if s == "0" then return .key
  unless s.startsWith "1" || s.startsWith "2" || s.startsWith "0" do
    throw s!"invalid file number in field spec: '{s}'"
  unless s.startsWith "1." || s.startsWith "2." do
    throw s!"invalid field specifier: '{s}'"
  let raw := (s.drop 2).copy
  let some n := raw.toNat? | throw s!"invalid field number: '{raw}'"
  if n == 0 then throw s!"invalid field number: '{raw}'"
  return if s.startsWith "1." then .left n else .right n

private def parseFormat (values : List String) : Except String Format := do
  let specs := values.filter (· != "auto")
  if specs.isEmpty then return if values.isEmpty then .natural else .autoWidth
  let fields := specs.flatMap fun s => s.splitToList (fun c => c == ',' || c == ' ' || c == '\t')
  return .selected (← fields.mapM column)

def parse (args : List String) : Except String Options := do
  let opts ← cli% args ["--header", "--check-order", "--nocheck-order", "-t" : required,
    "-1" : required, "-2" : required, "-j" : required, "-a" : required, "-v" : required,
    "-e" : required, "-o" : required]
  let [first, second] := opts.operands | throw "expected two input files"
  if first == "-" && second == "-" then throw "both files are standard input"
  let common := opts.get "-j" "1"
  let one ← parseNatural (opts.get "-1" common)
  let two ← parseNatural (opts.get "-2" common)
  if one == 0 || two == 0 then throw "fields start at 1"
  let filler := opts.get "-e" ""
  let mut result : Options := {
    first
    second
    sep := opts.get "-t" ""
    leftField := one
    rightField := two
    header := opts.has "--header"
    filler
  }
  let mut formats : List String := []
  for (flag, value) in opts.options.reverse do
    match flag with
    | "-a" | "-v" =>
      if flag == "-v" then result := { result with paired := false }
      match value.toNat? with
      | some 1 => result := { result with unpairedLeft := true }
      | some 2 => result := { result with unpairedRight := true }
      | _ => throw s!"invalid file number: '{value}'"
    | "-e" =>
      if value != filler then throw "conflicting empty-field replacement strings"
    | "-o" => formats := value :: formats
    | _ => pure ()
  -- Flags are stored newest first, so the last order switch wins.
  let order := match opts.flags.find? (· != "--header") with
    | some "--check-order" => OrderMode.check
    | some "--nocheck-order" => .ignore
    | _ => .normal
  return { result with order, format := ← parseFormat formats.reverse }

#guard (parse ["-j2", "-13", "a", "b"]).toOption.map (fun o => (o.leftField, o.rightField)) ==
  some (3, 2)
#guard (parse ["-j0", "a", "b"]).toOption.isNone
#guard (parse ["-", "-"]).toOption.isNone
#guard (parse ["-v2", "-a", "1", "a", "b"]).toOption.map
  (fun o => (o.unpairedLeft, o.unpairedRight, o.paired)) == some (true, true, false)
#guard (parse ["-a3", "a", "b"]).toOption.isNone
#guard (parse ["-eX", "-eY", "a", "b"]).toOption.isNone
#guard (parse ["-o", "1.0", "a", "b"]).toOption.isNone
#guard (parse ["-o", "2.1,0", "-o1.3 1.2", "a", "b"]).toOption.map (·.format) ==
  some (.selected [.right 1, .key, .left 3, .left 2])
#guard (parse ["--check-order", "--nocheck-order", "--header", "a", "b"]).toOption.map
  (·.order) == some .ignore

end Lutils.Join
