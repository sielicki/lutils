-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.BaseEncoding

namespace Lutils.BaseCommand

open BaseEncoding

structure Options where
  decode : Bool := false
  ignoreGarbage : Bool := false
  wrapColumns : Nat := 76

structure Command extends Options where
  format : Format
  file : String

inductive ParseError where
  | invalidWrap (value : String)
  | missingValue (arg : String)
  | unknownOption (arg : String)
  | missingFormat
  | extraOperand

def ParseError.message : ParseError → String
  | .invalidWrap value => s!"invalid wrap size: '{value}'"
  | .missingValue arg => s!"option '{arg}' requires an argument"
  | .unknownOption arg => s!"unrecognized option '{arg}'"
  | .missingFormat => "missing encoding type"
  | .extraOperand => "extra operand"

def ParseError.showHint : ParseError → Bool
  | .invalidWrap _ | .missingValue _ => false
  | _ => true

private def formatOf : String → Option Format
  | "--base64" => some (.power .base64)
  | "--base64url" => some (.power .base64url)
  | "--base32" => some (.power .base32)
  | "--base32hex" => some (.power .base32hex)
  | "--base16" => some (.power .base16)
  | "--base2msbf" => some (.power .base2msbf)
  | "--base2lsbf" => some (.power .base2lsbf)
  | "--base58" => some .base58
  | "--z85" => some .z85
  | _ => none

private def withColumns (opts : Options) (value : String) : Except ParseError Options :=
  match value.toNat? with
  | some n => .ok { opts with wrapColumns := n }
  | none => .error (.invalidWrap value)

private def expandShort (arg : String) : List String :=
  if arg.startsWith "-" && !arg.startsWith "--" && arg.length > 2 &&
      (arg.drop 1).toString.toList.all (fun c => "di".contains c) then
    (arg.drop 1).toString.toList.map (fun c => "-" ++ String.singleton c)
  else [arg]

/-- Record an extra operand without masking a later option error. -/
private inductive Files where
  | empty
  | one (name : String)
  | many

private def finish (format : Option Format) (opts : Options) (files : Files) (rest : List String) :
    Except ParseError Command :=
  match format with
  | none => .error .missingFormat
  | some fmt =>
    match files, rest with
    | .empty, [] => .ok ⟨opts, fmt, "-"⟩
    | .one file, [] | .empty, [file] => .ok ⟨opts, fmt, file⟩
    | _, _ => .error .extraOperand

def parse (initial : Option Format) (args : List String) : Except ParseError Command :=
  let (before, after) := args.span (· != "--")
  go initial {} .empty (before.flatMap expandShort ++ after)
where
  go (format : Option Format) (opts : Options) (files : Files) : List String → Except ParseError Command
    | [] => finish format opts files []
    | "--" :: rest => finish format opts files rest
    | arg :: rest => do
      if arg == "-d" || arg == "--decode" then
        go format { opts with decode := true } files rest
      else if arg == "-i" || arg == "--ignore-garbage" then
        go format { opts with ignoreGarbage := true } files rest
      else if arg == "-w" || arg == "--wrap" then
        let value :: tail := rest | throw (ParseError.missingValue arg)
        go format (← withColumns opts value) files tail
      else if arg.startsWith "--wrap=" then
        go format (← withColumns opts (arg.drop 7).copy) files rest
      else if arg.startsWith "-w" && arg.length > 2 then
        go format (← withColumns opts (arg.drop 2).copy) files rest
      else if let some fmt := formatOf arg then
        go (some fmt) opts files rest
      else if arg.startsWith "-" && arg != "-" then
        throw (ParseError.unknownOption arg)
      else
        let next := match files with
          | .empty => Files.one arg
          | _ => Files.many
        go format opts next rest

/-- A literal suffix succeeds precisely when a format was supplied and at
most one file remains. No suffix can act as a format or a wrapping option. -/
theorem parse_literal_iff (initial : Option Format) (args : List String) :
    (parse initial ("--" :: args)).toOption.isSome = true ↔
      initial.isSome = true ∧ args.length ≤ 1 := by
  change (finish initial {} .empty args).toOption.isSome = true ↔ _
  cases initial with
  | none => simp [finish, Except.toOption]
  | some fmt =>
    match args with
    | [] | [_] | _ :: _ :: _ => simp [finish, Except.toOption]

#guard match parse (some .z85) ["-di", "-w0", "--wrap", "9", "--", "-di"] with
  | .ok c => c.decode && c.wrapColumns == 9 && c.file == "-di"
  | _ => false
#guard match parse (some .base58) ["a", "b", "--wrap=bad"] with
  | .error (.invalidWrap "bad") => true
  | _ => false
#guard match parse none ["a", "b"] with
  | .error .missingFormat => true
  | _ => false
#guard match parse (some .z85) ["a", "--", "b"] with
  | .error .extraOperand => true
  | _ => false

/-- Keep the file and terminal handles at the boundary of the pure encoder. -/
private def encodePowerStream (codec : Codec) (columns : Nat) (file : String) : IO Unit := do
  let transducer : ByteStreamTransducer (EncodeStreamState codec columns) Unit :=
    { initial := EncodeStreamState.empty codec columns
      step := encodeStreamChunk codec columns
      finish := fun state => (finishEncodeStream codec columns state, ()) }
  runByteStream file ByteChunkSize.fourMiB transducer

private def decodePowerStream (codec : Codec) (ignoreGarbage : Bool)
    (file : String) : IO Bool := do
  let transducer : ByteStreamTransducer (DecodeStreamState codec) Bool :=
    { initial := .fast (FastDecodeWindow.empty codec)
      step := decodeStreamChunk codec ignoreGarbage
      finish := fun state =>
        let result := finishDecodeStream codec ignoreGarbage state
        (result.bytes, result.valid) }
  runByteStream file ByteChunkSize.fourMiB transducer

private def decodeFormatStream (format : Format) (ignoreGarbage : Bool)
    (file : String) : IO Bool :=
  match format with
  | .power codec => decodePowerStream codec ignoreGarbage file
  | .base58 =>
    let transducer : ByteStreamTransducer Base58DecodeState Bool :=
      { initial := {}
        step := base58DecodeChunk ignoreGarbage
        finish := fun state =>
          let result := finishBase58Decode state
          (result.bytes, result.valid) }
    runByteStream file ByteChunkSize.fourMiB transducer
  | .z85 =>
    let transducer : ByteStreamTransducer Z85DecodeState Bool :=
      { initial := {}
        step := z85DecodeChunk ignoreGarbage
        finish := fun state => (ByteArray.empty, finishZ85Decode state) }
    runByteStream file ByteChunkSize.fourMiB transducer

/-- Run an RFC 4648 encoder/decoder or the corresponding `basenc` format. -/
def run (initial : Option Format) (prog : String) (args : List String) : IO UInt32 := do
  if let some code ← handleMetaFlags prog s!"{prog} [OPTION]... [FILE]" args then return code
  let ⟨opts, format, file⟩ ← match parse initial args with
    | .ok command => pure command
    | .error err =>
      reportError prog err.message
      if err.showHint then IO.eprintln s!"Try '{prog} --help' for more information."
      return exitFail
  if !opts.decode then
    if let .power codec := format then
      try
        encodePowerStream codec opts.wrapColumns file
        return exitOk
      catch e =>
        reportFileError prog file e
        return exitFail
  else
    let valid ← try decodeFormatStream format opts.ignoreGarbage file catch e =>
      reportFileError prog file e
      return exitFail
    if valid then return exitOk
    reportError prog "invalid input"
    return exitFail
  let input ← try readOperandBytes file catch e =>
    reportFileError prog file e
    return exitFail
  let some output := encodeFormat format input | do
    reportError prog "invalid input (length must be multiple of 4 characters)"
    return exitFail
  writeStdout (wrap output opts.wrapColumns)
  return exitOk

end Lutils.BaseCommand
