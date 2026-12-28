-- SPDX-License-Identifier: Apache-2.0
/-
Usage: stdbuf [-i MODE] [-o MODE] [-e MODE] [--] COMMAND [ARG]...
Choose at least one stream. MODE is 0 for unbuffered, L for line-buffered
output or error, or a byte count with an optional size suffix (K, KB, KiB,
etc.). A suffix alone means one unit. Requires Linux and the bundled stream hook.
-/
import Lutils.Shared.ByteUnits
import Lutils.Shared.Common
import Lutils.Shared.ExecStatus

namespace Lutils

namespace Stdbuf

abbrev Size := Fin UInt64.size

inductive OutputMode where
  | line
  | bytes (size : Size)

def OutputMode.render : OutputMode → String
  | .line => "L"
  | .bytes n => toString n.val

structure Modes where
  input : Option Size := none
  output : Option OutputMode := none
  error : Option OutputMode := none

structure Command where
  modes : Modes
  cmd : String
  args : List String

inductive Error where
  | invalidOption (arg : String)
  | missingValue (arg : String)
  | invalidMode (value : String)
  | noMode
  | missingOperand

def Error.message : Error → String
  | .invalidOption arg => s!"invalid option '{arg}'"
  | .missingValue arg => s!"missing argument for '{arg}'"
  | .invalidMode value => s!"invalid mode '{value}'"
  | .noMode => "you must specify a buffering mode option"
  | .missingOperand => "missing operand"

private def sizePrefixes := "KMGTPEZYRQ".toList

-- A bare prefix uses binary units, as does an explicit IEC suffix.
private def unitRadix : List Char → Option Nat
  | [] | ['i', 'B'] => some ByteUnits.binaryStep
  | ['B'] | ['D'] => some ByteUnits.decimalStep
  | _ => none

private def bufferMultiplier (unit : List Char) : Option Nat := do
  let letter :: ending := unit | return 1
  let index := sizePrefixes.idxOf (if letter == 'k' then 'K' else letter)
  guard (index < sizePrefixes.length)
  return (← unitRadix ending) ^ (index + 1)

def checkedSize (bytes : Nat) : Option Size :=
  if h : bytes < UInt64.size then some ⟨bytes, h⟩ else none

/-- Overflow is rejected, so an accepted suffix product is never truncated. -/
theorem checkedSize_exact (bytes : Nat) (size : Size) :
    checkedSize bytes = some size ↔ bytes = size.val := by
  unfold checkedSize
  rcases size with ⟨n, hn⟩
  split <;> simp <;> omega

private def parseBufferSize (s : String) : Option Size := do
  let (digits, unit) := s.toList.span Char.isDigit
  let value ← if digits.isEmpty && !unit.isEmpty then some 1 else (String.ofList digits).toNat?
  let multiplier ← bufferMultiplier unit
  checkedSize (value * multiplier)

private inductive Stream where
  | input | output | error

private def setMode (m : Modes) (stream : Stream) (value : String) : Except Error Modes := do
  let bytes : Except Error Size := match parseBufferSize value with
    | some n => .ok n
    | none => .error (.invalidMode value)
  let output : Except Error OutputMode :=
    if value == "L" then .ok OutputMode.line else OutputMode.bytes <$> bytes
  match stream with
  | .input => return { m with input := some (← bytes) }
  | .output => return { m with output := some (← output) }
  | .error => return { m with error := some (← output) }

def Modes.configured (m : Modes) : Bool :=
  m.input.isSome || m.output.isSome || m.error.isSome

private def finish (m : Modes) (rest : List String) : Except Error Command :=
  if m.configured then
    match rest with
    | cmd :: tail => .ok ⟨m, cmd, tail⟩
    | [] => .error .missingOperand
  else .error .noMode

/-- Stop at the first operand so the child receives all its arguments unchanged. -/
def parse (args : List String) (m : Modes := {}) : Except Error Command :=
  match args with
  | [] => finish m []
  | "--" :: rest => finish m rest
  | arg :: rest => do
    if arg == "-" || !arg.startsWith "-" then return ← finish m args
    let names := [("-i", "--input", Stream.input), ("-o", "--output", Stream.output),
                  ("-e", "--error", Stream.error)]
    let some (short, long, stream) := names.find? (fun (s, l, _) =>
        arg.startsWith s || arg == l || arg.startsWith (l ++ "="))
      | throw (Error.invalidOption arg)
    if arg == short || arg == long then
      let value :: tail := rest | throw (Error.missingValue arg)
      return ← parse tail (← setMode m stream value)
    let optionLength := if arg.startsWith short then short.length else long.length + 1
    let value := (arg.drop optionLength).copy
    parse rest (← setMode m stream value)

theorem parse_separator (m : Modes) (h : m.configured = true) (cmd : String) (args : List String) :
    parse ("--" :: cmd :: args) m = .ok ⟨m, cmd, args⟩ := by
  change finish m (cmd :: args) = _
  simp [finish, h]

#guard ["K", "kiB", "KB", "kD", "2MiB", "2MB"].map (fun s => (parseBufferSize s).map Fin.val) ==
  [some 1024, some 1024, some 1000, some 1000, some 2097152, some 2000000]
#guard (parseBufferSize "18446744073709551615").map Fin.val == some 18446744073709551615
#guard (parseBufferSize "16EiB").isNone
#guard (parseBufferSize "0QB").map Fin.val == some 0
#guard match parse ["-i", "1KiB", "--output=L", "-o2kB", "-eL", "cmd", "--", "-iL"] with
  | .ok c => c.modes.input.map Fin.val == some 1024 &&
      c.modes.output.map OutputMode.render == some "2000" &&
      c.modes.error.map OutputMode.render == some "L" && c.args == ["--", "-iL"]
  | _ => false
#guard match parse ["-iL", "cmd"] with
  | .error (.invalidMode "L") => true
  | _ => false
example : parse [] = .error .noMode := rfl

end Stdbuf

-- LD_PRELOAD splits a list on spaces and colons. Reject an ambiguous
-- installation path before the loader could interpret it as multiple files.
private def Stdbuf.hookPath (exe : System.FilePath) : Option System.FilePath := do
  guard exe.isAbsolute
  let path := (← exe.parent) / "lib" / "lutils-stdbuf.so"
  guard (!path.toString.toList.any (fun c => c == ':' || c.isWhitespace))
  return path

#guard Stdbuf.hookPath "/opt/bin/stdbuf" == some "/opt/bin/lib/lutils-stdbuf.so"
#guard (Stdbuf.hookPath "bin/stdbuf").isNone
#guard (Stdbuf.hookPath "/foo:bar/stdbuf").isNone
#guard (Stdbuf.hookPath "/two words/stdbuf").isNone

private def stdbufLibrary : IO String := do
  unless System.Platform.isLinux do throw (IO.userError "requires Linux")
  let some path := Stdbuf.hookPath (← IO.appPath)
    | throw (IO.userError "invalid installation path for stdbuf")
  if let .ok md ← path.metadata.toBaseIO then
    if md.type == .file then return path.toString
  throw (IO.userError s!"missing stdbuf hook: {path}")

private def runBuffered (prog : String) (command : Stdbuf.Command) : IO UInt32 := do
  let ⟨modes, cmd, args⟩ := command
  let helper ← stdbufLibrary
  let inherited := (← IO.getEnv "LD_PRELOAD").getD ""
  let preload := if inherited.isEmpty then helper else inherited ++ ":" ++ helper
  let env := #[("LD_PRELOAD", some preload),
               ("_STDBUF_I", modes.input.map (fun size => toString size.val)),
               ("_STDBUF_O", modes.output.map Stdbuf.OutputMode.render),
               ("_STDBUF_E", modes.error.map Stdbuf.OutputMode.render)]
  try
    let child ← IO.Process.spawn { cmd, args := args.toArray, env }
    child.wait
  catch e =>
    reportFileError prog cmd e
    return ExecStatus.ofError e

def runStdbuf : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "stdbuf [-i MODE] [-o MODE] [-e MODE] COMMAND [ARG]..."
      (args.take 1) then return code
  try
    match Stdbuf.parse args with
    | .error e =>
      reportError prog e.message
      return ExecStatus.wrapperFailed
    | .ok c => runBuffered prog c
  catch e =>
    reportError prog (describeError e)
    return ExecStatus.wrapperFailed

/-- Standalone entry point for `stdbuf`. -/
abbrev StdbufApplet := AppletTag "stdbuf" runStdbuf

end Lutils
