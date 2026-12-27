-- SPDX-License-Identifier: Apache-2.0
import Lutils.Awk.Parser
import Lutils.Shared.DelimitedReader
import Lutils.Shared.PipeReader
import Lutils.Shared.TextApplet

namespace Lutils

private def awkReader (file : String) : IO DelimitedReader := do
  if file == "-" then
    let stdin ← IO.getStdin
    return { handle := { stdin with read := fun _ => readPipeChunk } }
  let path : System.FilePath := file
  let md ← path.metadata
  if md.type == .dir then throw (IO.userError "Is a directory")
  let handle ← IO.FS.Handle.mk path .read
  -- Buffered reads on a FIFO can wait for the entire request while the
  -- writer waits for our output. Request a single byte on nonregular paths.
  return { handle := IO.FS.Stream.ofHandle handle,
           chunkSize := if md.type == .file then ByteChunkSize.fourMiB.value else 1 }

def runAwk : Applet :=
  TextApplet.run "awk [-F SEP] [-v NAME=VALUE] (PROGRAM | -f FILE) [INPUT]..." fun args => do
    let opts ← IO.ofExcept (Awk.options args)
    let script ← match opts.source with
      | .script text => pure text
      | .file path => do
        let some text := String.fromUTF8? (← readOperandBytes path)
          | throw (IO.userError "invalid program encoding")
        pure text
    let program ← IO.ofExcept (Awk.parseProgram script)
    let (initial, header) := Awk.execute {} opts.vars program.initial
    if !header.isEmpty then writeStdout header
    if program.rule.isNone && program.ending.isNone then return exitOk
    let mut vars := initial
    let mut row : Awk.Record := {}
    for file in operandsOrStdin opts.files do
      let mut reader ← awkReader file
      row := { row with file, fnr := 0 }
      repeat
        let (next, record) ← reader.next
        reader := next
        let some record := record | break
        row := { file, nr := row.nr + 1, fnr := row.fnr + 1, line := record.bytes,
                 cols := Awk.fields record.bytes opts.separator }
        let (updated, bytes) := program.step row vars
        vars := updated
        if !bytes.isEmpty then writeStdout bytes
    if let some actions := program.ending then
      let (_, footer) := Awk.execute row vars actions
      if !footer.isEmpty then writeStdout footer
    return exitOk

abbrev AwkApplet := AppletTag "awk" runAwk

end Lutils
