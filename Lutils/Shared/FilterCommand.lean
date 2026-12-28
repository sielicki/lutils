-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Compression
import Lutils.Shared.FilterFile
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
  keep : Bool
  operands : List (String × Option String)
  deriving DecidableEq

private def outputName (codec : Compression) (mode : FilterMode) (path : String) :
    Except String String := do
  let suffix ← match codec with
    | .gzip => pure ".gz"
    | .lzop => pure ".lzo"
    | .bzip2 => pure ".bz2"
    | _ => throw "use -c to write named inputs to stdout"
  if mode = .encode then return path ++ suffix
  if codec == .gzip && path.endsWith ".tgz" then return (path.dropEnd 4).copy ++ ".tar"
  unless path.endsWith suffix do throw s!"{path}: unknown suffix"
  let dest := (path.dropEnd suffix.length).copy
  if dest.isEmpty || dest.endsWith "/" then throw s!"{path}: missing output filename"
  return dest

def FilterMode.target (mode : FilterMode) (codec : Compression) (stdout : Bool) (path : String) :
    Except String (Option String) :=
  if stdout = true ∨ mode = .test ∨ path = "-" then .ok none
  else some <$> outputName codec mode path

/-- Stdin, stdout and integrity tests never request a filesystem destination. -/
theorem FilterMode.target_none_iff (mode : FilterMode) (codec : Compression)
    (stdout : Bool) (path : String) :
    mode.target codec stdout path = .ok none ↔ stdout = true ∨ mode = .test ∨ path = "-" := by
  unfold FilterMode.target
  split
  next h => exact ⟨fun _ => h, fun _ => rfl⟩
  next h =>
    refine ⟨?_, fun bad => (h bad).elim⟩
    cases outputName codec mode path <;> simp

def parseCommand (codec : Compression) (action : Action) (args : List String) :
    Except String FilterPlan := do
  let (options, positional) := splitDoubleDash args
  let mut files := #[]
  let mut stdout := action == .cat
  let mut encode := action == .encode
  let mut testOnly := false
  let mut keep := codec == .lzop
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
          | 'k' => keep := true
          | _ => throw s!"unsupported option: -{flag}"
      else files := files.push arg
  let mode : FilterMode := if testOnly then .test else if encode then .encode else .decode
  let inputs := operandsOrStdin (files.toList ++ positional)
  let operands ← inputs.mapM fun path => do
    return (path, ← mode.target codec stdout path)
  return ⟨mode, keep, operands⟩

-- LZMA-alone has no magic. Its decoder checks the properties and dictionary size.
private def decodeInput (codec : Compression) (path : String) (data : ByteArray) :
    Except String ByteArray :=
  if codec != .lzma && detect data != codec then .error s!"{path}: invalid compressed input"
  else codec.decode data

private def FilterMode.transform (mode : FilterMode) (codec : Compression) (path : String) :
    ByteArray → Except String ByteArray :=
  match mode with
  | .encode => codec.encode
  | .decode | .test => decodeInput codec path

def FilterMode.output (mode : FilterMode) (codec : Compression) (path : String) (data : ByteArray) :
    Except String (Option ByteArray) :=
  (fun bytes => if mode = .test then none else some bytes) <$> mode.transform codec path data

/-- Testing reports exactly the same failures as decoding and discards all output. -/
theorem FilterMode.test_output (codec : Compression) (path : String) (data : ByteArray) :
    FilterMode.test.output codec path data =
      (fun _ => none) <$> FilterMode.decode.output codec path data := by
  dsimp only [FilterMode.output, FilterMode.transform]
  cases decodeInput codec path data <;> rfl

#guard parseCommand .lzop .encode ["f"] = .ok ⟨.encode, true, [("f", some "f.lzo")]⟩
#guard parseCommand .lzop .decode ["f.lzo"] = .ok ⟨.decode, true, [("f.lzo", some "f")]⟩
#guard parseCommand .gzip .encode [] = .ok ⟨.encode, false, [("-", none)]⟩
#guard parseCommand .gzip .encode ["a"] = .ok ⟨.encode, false, [("a", some "a.gz")]⟩
#guard parseCommand .bzip2 .encode ["-k", "a", "-"] =
  .ok ⟨.encode, true, [("a", some "a.bz2"), ("-", none)]⟩
#guard parseCommand .gzip .decode ["x.tgz"] = .ok ⟨.decode, false, [("x.tgz", some "x.tar")]⟩
#guard parseCommand .bzip2 .encode ["-dk", "a.bz2"] = .ok ⟨.decode, true, [("a.bz2", some "a")]⟩
#guard parseCommand .gzip .cat ["a", "b"] = .ok ⟨.decode, false, [("a", none), ("b", none)]⟩
#guard parseCommand .gzip .encode ["x", "-kdc", "--", "-t"] =
  .ok ⟨.decode, true, [("x", none), ("-t", none)]⟩
#guard parseCommand .gzip .encode ["--test", "-dc", "a"] = .ok ⟨.test, false, [("a", none)]⟩
#guard parseCommand .xz .decode ["-", "a"] = .error "use -c to write named inputs to stdout"
#guard parseCommand .gzip .encode ["file", "-kx"] = .error "unsupported option: -x"
#guard FilterMode.test.output .xz "bad" ByteArray.empty = .error "bad: invalid compressed input"

/-- Read and emit one operand at a time, after validating the entire command. -/
def command (codec : Compression) (action : Action) : Applet :=
    TextApplet.run (if codec == .gzip || codec == .bzip2 || codec == .lzop then "[OPTIONS] [-ck] [FILE...]"
                    else "[OPTIONS] [-c FILE...]") fun args => do
  let plan ← IO.ofExcept (parseCommand codec action args)
  for (path, target) in plan.operands do
    if let some dest := target then
      filterFile path dest plan.keep (plan.mode.transform codec path)
    else
      let bytes ← readOperandBytes path
      if let some output ← IO.ofExcept (plan.mode.output codec path bytes) then writeStdout output
  return exitOk

end Lutils.Compression
