-- SPDX-License-Identifier: Apache-2.0
/- Tee utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

/-- `tee [-a] [FILE]...`: copy stdin to stdout and each file. -/
def runTee : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tee [OPTION]... [FILE]..." args then
    return code
  let (before, positional) := splitDoubleDash args
  let mut append := false
  let mut filesRev : List String := []
  for a in before do
    if a == "-a" || a == "--append" then
      append := true
    else if a == "-i" || a == "--ignore-interrupts" then
      pure ()
    else if a.startsWith "-" && a.length > 1 then
      reportError prog s!"invalid option -- '{a}'"
      return exitFail
    else
      filesRev := a :: filesRev
  let files := filesRev.reverse ++ positional
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  let mut outputs := #[("'standard output'", stdout)]
  let mut status := exitOk
  for file in files do
    try
      let h ← IO.FS.Handle.mk file (if append then .append else .write)
      outputs := outputs.push (file, IO.FS.Stream.ofHandle h)
    catch e =>
      reportFileError prog file e
      status := exitFail
  while !outputs.isEmpty do
    let chunk ← stdin.read 8192
    if chunk.isEmpty then break
    let mut i := 0
    while h : i < outputs.size do
      let (name, stream) := outputs[i]
      try
        stream.write chunk
        -- A buffered write may only fail when the stream is flushed.
        stream.flush
        i := i + 1
      catch e =>
        if isBrokenPipe e then return status
        match e with
        | .resourceExhausted _ _ details => reportError prog s!"{name}: {details.capitalize}"
        | _ => reportFileError prog name e
        status := exitFail
        -- The next output moves into this slot and still needs this chunk.
        outputs := outputs.eraseIdx i h
  return status

/-- Standalone entry point for `tee`. -/
abbrev TeeApplet := AppletTag "tee" runTee

end Lutils
