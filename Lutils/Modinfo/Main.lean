-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Compression
import Lutils.Shared.TextApplet

namespace Lutils

private def moduleShortcuts := [
  ("-n", "filename"), ("-a", "author"), ("-d", "description"),
  ("-l", "license"), ("-p", "parm")]

private def moduleFields (opts : TextApplet.Args) : List String :=
  let chosen := moduleShortcuts.filterMap fun (flag, name) =>
    if opts.has flag then some name else none
  if let some (_, key) := opts.options.head? then key :: chosen
  else if !chosen.isEmpty then chosen
  else moduleShortcuts.map Prod.snd ++
    ["version", "alias", "srcversion", "depends", "uts_release", "intree", "vermagic", "firmware"]

/-- Only decode field names. Metadata values are byte strings and may repeat. -/
private def moduleRecords (data : ByteArray) (fields : List String) :
    Array (String × ByteArray) := Id.run do
  let mut records := #[]
  let mut key : Option String := none
  let mut start := 0
  for i in [:data.size] do
    let byte := data[i]!
    if byte == 0 then
      if let some name := key then
        records := records.push (name, data.extract start i)
      key := none
      start := i + 1
    else if key.isNone && byte == 0x80 then
      start := i + 1
    else if key.isNone && byte == 61 && i - start <= 255 then
      if let some name := String.fromUTF8? (data.extract start i) then
        if fields.contains name then
          key := some name
          start := i + 1
  return records

private def inspectModule (file : String) (fields : List String) (nul : Bool) : IO Unit := do
  let input ← IO.FS.readBinFile file
  let data ← (Compression.detect input).apply input false
  let records := moduleRecords data fields
  let out ← IO.getStdout
  let emit := fun (name : String) (value : ByteArray) => do
    if fields.length > 1 then out.putStr (name ++ ":" ++ TextApplet.spaces (15 - name.length))
    out.write value
    out.putStr (if nul then "\x00" else "\n")
  for name in fields do
    if name == "filename" then emit name file.toUTF8
    else
      for (key, value) in records do
        if key == name then emit key value
  out.flush

def runModinfo : Applet :=
  TextApplet.run "modinfo [-0] [-a] [-d] [-l] [-p] [-n] [-F FIELD] FILE..." fun args => do
    let opts ← TextApplet.parse args ["-0", "-a", "-d", "-l", "-p", "-n"] ["-F"]
    let fields := moduleFields opts
    if opts.operands.isEmpty || fields.contains "" then throw (IO.userError "expected field and file")
    let mut code := exitOk
    for path in opts.operands do
      try inspectModule path fields (opts.has "-0")
      catch e =>
        if isBrokenPipe e then throw e
        reportFileError "modinfo" path e
        code := exitFail
    return code

abbrev ModinfoApplet := AppletTag "modinfo" runModinfo

end Lutils
