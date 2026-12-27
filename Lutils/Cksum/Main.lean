-- SPDX-License-Identifier: Apache-2.0
/- Cksum utility implementation (subset: no `blake2b`, `sm3`, or `sha3` yet). -/
import Lutils.Shared.BaseEncoding
import Lutils.Shared.Checksum
import Lutils.Shared.LegacySum

namespace Lutils

open LegacySum

private inductive CksumKind where
  | crc | crc32b | bsd | sysv
  | digest (alg : Checksum.Algorithm)
  | unsupported (name : String)
  | invalid (name : String)

/-- Extract the cksum-specific options before the first `--`. -/
private def extractAlg (args : List String) :
    Option String × Option String × Bool × List String := Id.run do
  let (before, after) := args.span (· != "--")
  let mut alg : Option String := none
  let mut len : Option String := none
  let mut raw := false
  let mut rest : List String := []
  let mut i := 0
  let arr := before.toArray
  while i < arr.size do
    let arg := arr.getD i ""
    if arg == "-a" || arg == "--algorithm" then
      alg := arr[i + 1]?
      i := i + 2
    else if arg.startsWith "--algorithm=" then
      alg := some (arg.drop "--algorithm=".length).toString
      i := i + 1
    else if arg.startsWith "-a" && arg.length > 2 then
      alg := some (arg.drop 2).toString
      i := i + 1
    else if arg == "-l" || arg == "--length" then
      len := arr[i + 1]?
      i := i + 2
    else if arg.startsWith "--length=" then
      len := some (arg.drop "--length=".length).toString
      i := i + 1
    else if arg.startsWith "-l" && arg.length > 2 then
      len := some (arg.drop 2).toString
      i := i + 1
    else
      if arg == "--raw" then raw := true else rest := arg :: rest
      i := i + 1
  return (alg, len, raw, rest.reverse ++ after)

#guard extractAlg ["-asha256", "--raw", "--", "--raw"] ==
  (some "sha256", none, true, ["--", "--raw"])
#guard extractAlg ["--", "--raw"] == (none, none, false, ["--", "--raw"])

private def resolveKind (alg : Option String) (len : Option String) : CksumKind :=
  match alg with
  | none => .crc
  | some "crc" => .crc
  | some "crc32b" => .crc32b
  | some "bsd" => .bsd
  | some "sysv" => .sysv
  | some "md5" => .digest .md5
  | some "sha1" => .digest .sha1
  | some "sha224" => .digest .sha224
  | some "sha256" => .digest .sha256
  | some "sha384" => .digest .sha384
  | some "sha512" => .digest .sha512
  | some "sha2" =>
      match len with
      | some "224" => .digest .sha224
      | some "256" => .digest .sha256
      | some "384" => .digest .sha384
      | some "512" => .digest .sha512
      | _ => .unsupported "sha2"
  | some "blake2b" => .unsupported "blake2b"
  | some "sm3" => .unsupported "sm3"
  | some "sha3" => .unsupported "sha3"
  | some name => .invalid name

private def invalidAlg (prog name : String) : IO UInt32 := do
  reportError prog s!"invalid argument '{name}' for '--algorithm'"
  IO.eprintln "Valid arguments are:"
  for valid in ["bsd", "sysv", "crc", "crc32b", "md5", "sha1", "sha224", "sha256",
      "sha384", "sha512", "sha2", "sha3", "blake2b", "sm3"] do
    IO.eprintln s!"  - '{valid}'"
  IO.eprintln s!"Try '{prog} --help' for more information."
  return exitFail

/-- GNU writes the legacy integer checksums in network byte order. -/
private def raw16 (n : Nat) : ByteArray :=
  ByteArray.mk #[(n >>> 8).toUInt8, n.toUInt8]

private def raw32 (n : UInt32) : ByteArray :=
  ByteArray.mk #[(n >>> 24).toUInt8, (n >>> 16).toUInt8, (n >>> 8).toUInt8, n.toUInt8]

#guard raw16 0xab == ByteArray.mk #[0, 0xab]
#guard raw32 0x01ff0002 == ByteArray.mk #[1, 255, 0, 2]

/-- The digest frontend supplies hexadecimal text. Decode only that fixed-size
result, without a filename, size, or record terminator. -/
private def rawBytes (kind : CksumKind) (data : ByteArray) : Except String ByteArray := do
  match kind with
  | .bsd => return raw16 (bsdChecksum data)
  | .sysv => return raw16 (sysvChecksum data)
  | .crc => return raw32 (cksumCrc data)
  | .crc32b => return raw32 (crc32b data)
  | .digest alg =>
    let decoded := BaseEncoding.decode .base16 false (alg.digest data).toUTF8
    unless decoded.valid && decoded.bytes.size * 2 == alg.hexLength do
      throw "invalid hexadecimal digest"
    return decoded.bytes
  | _ => throw "unsupported checksum algorithm"

private def runLegacy (kind : CksumKind) (prog : String) (allFiles : List String)
    (zero : Bool) : IO UInt32 := do
  let mut good := true
  for file in operandsOrStdin allFiles do
    try
      let data ← readOperandBytes file
      let name := if allFiles.isEmpty then none else some file
      let line := match kind with
        | .bsd => renderBsd data name zero
        | .sysv => renderSysv data name zero
        | .crc32b =>
            s!"{crc32b data} {data.size}" ++
              (match name with | some n => " " ++ n | none => "") ++
              if zero then "\x00" else "\n"
        | _ =>
            s!"{cksumCrc data} {data.size}" ++
              (match name with | some n => " " ++ n | none => "") ++
              if zero then "\x00" else "\n"
      putStr line
    catch e =>
      reportFileError prog file e
      good := false
  return if good then exitOk else exitFail

/-- `cksum [OPTION]... [FILE]...`: POSIX CRC by default; digest algorithms
via `-a`, with tagged output unless `--untagged` is given. -/
def runCksum : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "cksum [OPTION]... [FILE]..." args then
    return code
  let (alg, len, raw, rest) := extractAlg args
  match alg, len with
  | _, some _ =>
      unless alg == some "blake2b" || alg == some "sha2" || alg == some "sha3" do
        reportError prog "--length is only supported with --algorithm blake2b, sha2, or sha3"
        return exitFail
  | _, none => pure ()
  let kind := resolveKind alg len
  match kind with
  | .invalid name => return ← invalidAlg prog name
  | .unsupported "sha2" =>
      reportError prog "--algorithm=sha2 requires specifying --length 224, 256, 384, or 512"
      return exitFail
  | .unsupported name =>
      reportError prog s!"algorithm '{name}' is not yet implemented in lutils"
      return exitFail
  | _ => pure ()
  if raw && (rest.takeWhile (· != "--")).contains "--base64" then
    reportError prog "--base64 and --raw are mutually exclusive"
    IO.eprintln s!"Try '{prog} --help' for more information."
    return exitFail
  let some opts ← Checksum.parse prog true rest | return exitFail
  if opts.check && alg.isSome then
    match kind with
    | .digest _ => pure ()
    | _ =>
      reportError prog "--check is not supported with --algorithm={bsd,sysv,crc,crc32b}"
      return exitFail
  if let some message := opts.usageError true then
    reportError prog message
    IO.eprintln s!"Try '{prog} --help' for more information."
    return exitFail
  if raw then
    if opts.files.length > 1 then
      reportError prog "the --raw option is not supported with multiple files"
      return exitFail
    -- Verification still reads a text manifest and prints its usual status.
    unless opts.check do
      let file := opts.files.headD "-"
      try
        writeStdout (← IO.ofExcept (rawBytes kind (← readOperandBytes file)))
        return exitOk
      catch e =>
        reportFileError prog file e
        return exitFail
  match kind with
  | .digest algorithm => Checksum.runParsed algorithm prog opts
  | _ =>
    if opts.check then Checksum.runCksumCheckAny prog opts
    else runLegacy kind prog opts.files opts.zero

/-- Standalone entry point for `cksum`. -/
abbrev CksumApplet := AppletTag "cksum" runCksum

end Lutils
