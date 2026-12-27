-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils.LineEndings

inductive Format where
  | unix | dos
  deriving BEq

/-- Each input byte is independent. Discard CR even when it is not part of CRLF. -/
def convert (format : Format) (input : ByteArray) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  for byte in input do
    if byte == 13 then continue
    if byte == 10 && format == .dos then out := out.push 13
    out := out.push byte
  return out

@[extern "lu_sed_replace_file"] private opaque replaceFile (input : @& IO.FS.Handle)
    (name backup : @& String) (contents : @& ByteArray) : IO Unit

private def edit (format : Format) (path : System.FilePath) : IO Unit := do
  let target ← IO.FS.realPath path
  if (← target.metadata).type != .file then throw (IO.userError "expected a regular file")
  let file ← IO.FS.Handle.mk target .read
  let data ← (IO.FS.Stream.ofHandle file).readBinToEnd
  -- Rename a converted copy over the resolved target only after a complete write.
  replaceFile file target.toString "" (convert format data)

def command (defaultFormat : Format) : Applet := fun prog args =>
  TextApplet.run (prog ++ " [-u|-d] [FILE]...") (fun args => do
    let opts ← TextApplet.parse args ["-u", "-d"] []
    if opts.has "-u" && opts.has "-d" then
      throw (IO.userError "conflicting conversion directions")
    let format := match opts.flags.head? with
      | some "-d" => Format.dos
      | some "-u" => Format.unix
      | _ => defaultFormat
    if opts.operands.isEmpty then
      let converter : ByteStreamTransducer Unit Unit :=
        { initial := ()
          step := fun _ bytes => ((), convert format bytes)
          finish := fun _ => (ByteArray.empty, ()) }
      runByteStream "-" .fourMiB converter
    else
      for path in opts.operands do
        try edit format path
        catch e =>
          reportFileError prog path e
          return exitFail
    return exitOk) prog args

end Lutils.LineEndings
