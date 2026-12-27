-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Compression
import Lutils.Shared.TextApplet

namespace Lutils.Compression

inductive Action where
  | encode | decode | cat
  deriving BEq

inductive FilterMode where
  | encode | decode | test
  deriving DecidableEq

structure FilterPlan where
  mode : FilterMode
  operands : List String
  deriving DecidableEq

/-- Without a stdout request, a named input is safe only in test mode. -/
def FilterMode.plan (mode : FilterMode) (stdout : Bool) (files : List String) :
    Except String FilterPlan :=
  if stdout = true ∨ mode = .test ∨ files.all (· == "-") = true then
    .ok ⟨mode, operandsOrStdin files⟩
  else .error "use -c to write named inputs to stdout"

theorem FilterMode.plan_iff (mode : FilterMode) (stdout : Bool) (files : List String) :
    mode.plan stdout files = .ok ⟨mode, operandsOrStdin files⟩ ↔
      stdout = true ∨ mode = .test ∨ ∀ path ∈ files, path = "-" := by
  unfold FilterMode.plan
  split <;> simp_all [List.all_eq_true]

def parseCommand (action : Action) (args : List String) : Except String FilterPlan := do
  let (options, positional) := splitDoubleDash args
  let mut files := #[]
  let mut stdout := action == .cat
  let mut encode := action == .encode
  let mut testOnly := false
  for arg in options do
    match arg with
    | "--stdout" | "--to-stdout" => stdout := true
    | "--decompress" | "--uncompress" => encode := false
    | "--test" => testOnly := true
    | _ =>
      if arg.startsWith "-" && arg != "-" then
        for flag in arg.toList.tail do
          match flag with
          | 'c' => stdout := true
          | 'd' => encode := false
          | 't' => testOnly := true
          | 'k' => pure ()
          | _ => throw s!"unsupported option: -{flag}"
      else files := files.push arg
  let mode : FilterMode := if testOnly then .test else if encode then .encode else .decode
  mode.plan stdout (files.toList ++ positional)

-- LZMA-alone has no magic. Its decoder checks the properties and dictionary size.
private def decodeInput (codec : Compression) (path : String) (data : ByteArray) :
    Except String ByteArray :=
  if codec != .lzma && detect data != codec then .error s!"{path}: invalid compressed input"
  else codec.transform data false

def FilterMode.output (mode : FilterMode) (codec : Compression) (path : String) (data : ByteArray) :
    Except String (Option ByteArray) :=
  match mode with
  | .encode => some <$> codec.transform data true
  | .decode => some <$> decodeInput codec path data
  | .test => (fun _ => none) <$> decodeInput codec path data

/-- Testing reports exactly the same failures as decoding and discards all output. -/
theorem FilterMode.test_output (codec : Compression) (path : String) (data : ByteArray) :
    FilterMode.test.output codec path data =
      (fun _ => none) <$> FilterMode.decode.output codec path data := by
  unfold FilterMode.output
  cases decodeInput codec path data <;> rfl

#guard parseCommand .encode [] = .ok ⟨.encode, ["-"]⟩
#guard parseCommand .cat ["a", "b"] = .ok ⟨.decode, ["a", "b"]⟩
#guard parseCommand .encode ["x", "-kdc", "--", "-t"] = .ok ⟨.decode, ["x", "-t"]⟩
#guard parseCommand .encode ["--test", "-dc", "a"] = .ok ⟨.test, ["a"]⟩
#guard parseCommand .decode ["-", "a"] = .error "use -c to write named inputs to stdout"
#guard parseCommand .encode ["file", "-kx"] = .error "unsupported option: -x"
#guard FilterMode.test.output .xz "bad" ByteArray.empty = .error "bad: invalid compressed input"

/-- Read and emit one operand at a time, after validating the entire command. -/
def command (codec : Compression) (action : Action) : Applet :=
    TextApplet.run "[OPTIONS] [-c FILE...]" fun args => do
  let plan ← IO.ofExcept (parseCommand action args)
  for path in plan.operands do
    let bytes ← readOperandBytes path
    if let some output ← IO.ofExcept (plan.mode.output codec path bytes) then writeStdout output
  return exitOk

end Lutils.Compression
