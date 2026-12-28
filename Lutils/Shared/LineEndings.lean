-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.ByteFold
import Lutils.Shared.Filesystem
import Lutils.Shared.TextApplet

namespace Lutils.LineEndings

inductive Format where
  | unix | dos
  deriving BEq

/-- The list specification makes the two-byte DOS newline explicit. -/
def translated (format : Format) (byte : UInt8) : List UInt8 :=
  if byte == Ascii.Control.cr.byte then []
  else if byte == Ascii.Control.lf.byte && format == .dos then [Ascii.Control.cr.byte, byte]
  else [byte]

/-- Emit directly into a packed buffer without building a list per byte. -/
@[inline] private def emit (format : Format) (out : ByteArray) (byte : UInt8) : ByteArray :=
  if byte == Ascii.Control.cr.byte then out
  else if byte == Ascii.Control.lf.byte && format == .dos then
    (out.push Ascii.Control.cr.byte).push byte
  else out.push byte

def convert (format : Format) (input : ByteArray) : ByteArray :=
  foldBytes (emit format) ByteArray.empty input

private theorem emit_spec (format : Format) (out : ByteArray) (byte : UInt8) :
    (emit format out byte).data.toList = out.data.toList ++ translated format byte := by
  unfold emit translated
  split
  · simp
  · split <;> simp

theorem convert_spec (format : Format) (input : ByteArray) :
    (convert format input).data.toList = input.data.toList.flatMap (translated format) := by
  have aux (bytes : List UInt8) (out : ByteArray) :
      (bytes.foldl (emit format) out).data.toList =
        out.data.toList ++ bytes.flatMap (translated format) := by
    induction bytes generalizing out with
    | nil => simp
    | cons b bs ih =>
      rw [List.foldl_cons, ih, emit_spec]
      simp [List.append_assoc]
  rw [convert, foldBytes_eq_foldl]
  exact aux input.data.toList ByteArray.empty

/-- A read may split a CRLF pair without changing the result. -/
theorem convert_append (format : Format) (a b : ByteArray) :
    convert format (a ++ b) = convert format a ++ convert format b := by
  apply ByteArray.ext
  apply Array.ext'
  simp only [convert_spec, ByteArray.toList_data_append, List.flatMap_append]

private theorem translated_twice (target first : Format) (b : UInt8) :
    (translated first b).flatMap (translated target) = translated target b := by
  by_cases cr : b = Ascii.Control.cr.byte
  · subst b
    cases target <;> cases first <;> decide
  by_cases lf : b = Ascii.Control.lf.byte
  · subst b
    cases target <;> cases first <;> decide
  simp [translated, cr, lf]

/-- The last requested format determines the result. This also implies
idempotence when both conversions have the same target format. -/
theorem convert_twice (target first : Format) (input : ByteArray) :
    convert target (convert first input) = convert target input := by
  apply ByteArray.ext
  apply Array.ext'
  simp only [convert_spec, List.flatMap_assoc, translated_twice]

def options (fallback : Format) (args : List String) : Except String (Format × List String) := do
  let opts ← TextApplet.parseArgs args ["-u", "-d"] []
  if opts.has "-u" && opts.has "-d" then throw "conflicting conversion directions"
  let format := if opts.has "-u" then Format.unix else if opts.has "-d" then Format.dos else fallback
  return (format, opts.operands)

private def converter (format : Format) : ByteStreamTransducer Unit Unit :=
  { initial := ()
    step := fun _ bytes => ((), convert format bytes)
    finish := fun _ => (ByteArray.empty, ()) }

#guard convert .unix "a\r\r\nb\rc".toUTF8 == "a\nbc".toUTF8
#guard convert .dos (ByteArray.mk #[0, 13, 10, 255, 10]) == ByteArray.mk #[0, 13, 10, 255, 13, 10]
#guard (options .unix ["-d", "--", "-u"]).toOption == some (.dos, ["-u"])
#guard (options .dos ["-u", "file"]).toOption == some (.unix, ["file"])
#guard (options .unix ["-u", "-d"]).toOption.isNone

private def edit (format : Format) (path : System.FilePath) : IO Unit := do
  let target ← IO.FS.realPath path
  if (← target.metadata).type != .file then throw (IO.userError "expected a regular file")
  let file ← IO.FS.Handle.mk target .read
  let data ← (IO.FS.Stream.ofHandle file).readBinToEnd
  -- Rename a converted copy over the resolved target only after a complete write.
  Filesystem.replaceFile file target.toString "" (convert format data)

def command (defaultFormat : Format) : Applet := fun prog args =>
  TextApplet.run (prog ++ " [-u|-d] [FILE]...") (fun args => do
    let (format, files) ← IO.ofExcept (options defaultFormat args)
    if files.isEmpty then
      runByteStream "-" .fourMiB (converter format)
    else
      for path in files do
        try edit format path
        catch e =>
          reportFileError prog path e
          return exitFail
    return exitOk) prog args

end Lutils.LineEndings
